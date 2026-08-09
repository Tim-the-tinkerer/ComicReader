import AppKit
import Foundation
import PDFKit

/// PDF as a comic: each PDF page is one comic page, rendered on demand to PNG.
final class PDFComicArchive: ComicArchive {
    let fileURL: URL
    let format: ComicFormat = .pdf
    let pages: [ComicPage]
    let isPasswordProtected: Bool

    private let document: PDFDocument
    /// Render scale: PDF points → bitmap pixels (2 ≈ Retina).
    private let renderScale: CGFloat = 2

    init(url: URL, password: String? = nil) throws {
        fileURL = url.standardizedFileURL

        guard let document = PDFDocument(url: fileURL) else {
            throw ComicArchiveError.listingFailed(fileURL.lastPathComponent)
        }

        let suppliedPassword = password != nil
        var usedPassword = false

        if document.isLocked {
            guard let password else {
                throw ComicArchiveError.passwordRequired
            }
            guard document.unlock(withPassword: password) else {
                throw ComicArchiveError.incorrectPassword
            }
            usedPassword = !password.isEmpty
        } else if document.isEncrypted, document.pageCount == 0, !suppliedPassword {
            // Edge case: encrypted with no accessible pages until unlocked.
            throw ComicArchiveError.passwordRequired
        }

        guard document.pageCount > 0 else {
            throw ComicArchiveError.noPages
        }

        // Verify first page is renderable (catches residual lock issues).
        guard document.page(at: 0) != nil else {
            if suppliedPassword {
                throw ComicArchiveError.incorrectPassword
            }
            throw ComicArchiveError.passwordRequired
        }

        self.document = document
        isPasswordProtected = usedPassword
        pages = (0..<document.pageCount).map { index in
            ComicPage(path: String(format: "Page %d", index + 1), index: index)
        }
    }

    func data(for page: ComicPage) throws -> Data {
        guard page.index >= 0, page.index < document.pageCount,
              let pdfPage = document.page(at: page.index) else {
            throw ComicArchiveError.extractionFailed(page.path)
        }

        let media = pdfPage.bounds(for: .mediaBox)
        guard media.width > 1, media.height > 1 else {
            throw ComicArchiveError.invalidImageData
        }

        let pixelWidth = max(1, Int((media.width * renderScale).rounded(.up)))
        let pixelHeight = max(1, Int((media.height * renderScale).rounded(.up)))
        let pointSize = media.size

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw ComicArchiveError.invalidImageData
        }
        // Point size matches media box so PDF draw coordinates align 1:1.
        rep.size = pointSize

        NSGraphicsContext.saveGraphicsState()
        guard let nsContext = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            throw ComicArchiveError.invalidImageData
        }
        NSGraphicsContext.current = nsContext
        nsContext.imageInterpolation = .high

        let cg = nsContext.cgContext
        // White paper background.
        cg.setFillColor(NSColor.white.cgColor)
        cg.fill(CGRect(origin: .zero, size: pointSize))

        // PDFPage.draw expects a CGContext with PDF-style bottom-left origin.
        // NSBitmapImageRep's CGContext already uses that convention — do NOT Y-flip
        // (flipping was rendering pages upside down).
        // Also account for mediaBox origin offsets (non-zero crop boxes).
        cg.saveGState()
        cg.translateBy(x: -media.origin.x, y: -media.origin.y)
        pdfPage.draw(with: .mediaBox, to: cg)
        cg.restoreGState()

        NSGraphicsContext.restoreGraphicsState()

        guard let png = rep.representation(using: .png, properties: [:]), !png.isEmpty else {
            throw ComicArchiveError.invalidImageData
        }
        return png
    }
}
