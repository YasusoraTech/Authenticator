//
//  ImportInputReader.swift
//  Authenticator
//
//  Copyright (c) 2026 Yasusora Technologies AB
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import CoreImage
import Foundation
import ImageIO

enum ImportInput {
    case text(String)
    case data(Data)
    case file(URL)
}

enum ImportInputReader {
    static func read(_ input: ImportInput, registry: ImportParserRegistry, password: String? = nil) throws -> [TokenImport.Parsed] {
        if case .text(let text) = input {
            return [try registry.parse(Data(text.utf8), password: password)]
        }
        let data: Data
        switch input {
        case .data(let contents):
            data = contents
        case .file(let file):
            data = try capture(file)
        case .text:
            throw TokenImport.Failure.invalidFile
        }
        guard data.count <= TokenImport.maximumFileSize else { throw TokenImport.Failure.tooLarge }
        if let image = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetType(image) != nil {
            return try readImage(image, registry: registry)
        }
        return [try registry.parse(data, password: password)]
    }

    /// Reads a file input into memory, so later reads (such as a password retry) use
    /// exactly the bytes that were read first, even if the file changes or disappears.
    static func captured(_ input: ImportInput) throws -> ImportInput {
        guard case .file(let file) = input else { return input }
        return .data(try capture(file))
    }

    static func capture(_ file: URL) throws -> Data {
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: TokenImport.maximumFileSize + 1) ?? Data()
        guard data.count <= TokenImport.maximumFileSize else { throw TokenImport.Failure.tooLarge }
        return data
    }

    private static func readImage(_ source: CGImageSource, registry: ImportParserRegistry) throws -> [TokenImport.Parsed] {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4_096,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw TokenImport.Failure.invalidFile
        }
        guard let detector = CIDetector(ofType: CIDetectorTypeQRCode,
                                        context: nil,
                                        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else {
            throw TokenImport.Failure.invalidFile
        }
        let messages = detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.filter {
            $0.lowercased().hasPrefix("otpauth:") || $0.lowercased().hasPrefix("otpauth-migration:")
        }
        guard !messages.isEmpty else { throw TokenImport.Failure.noAccounts }
        return try messages.map { try registry.parse(Data($0.utf8)) }
    }
}
