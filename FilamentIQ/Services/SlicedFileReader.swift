import FilamentIQCore
import Foundation

/// Opens a file from a slicer and takes the print time and the material out of it.
enum SlicedFileReader {
    enum Problem: LocalizedError {
        case unreadable, notSliced, noFacts

        var errorDescription: String? {
            switch self {
            case .unreadable: "This file could not be opened."
            case .notSliced: "This 3MF file holds a model that has not been sliced yet. Slice it, then export the sliced file."
            case .noFacts: "No print time or material was found in this file. G-code from PrusaSlicer, OrcaSlicer, Bambu Studio and Cura works, and so do sliced 3MF files."
            }
        }
    }

    static func read(_ url: URL) throws -> SlicedFile {
        let isAllowed = url.startAccessingSecurityScopedResource()
        defer { if isAllowed { url.stopAccessingSecurityScopedResource() } }
        let file = url.pathExtension.lowercased() == "3mf" ? try archive(url) : try gcode(url)
        guard !file.isEmpty else { throw Problem.noFacts }
        return file
    }

    /// G-code can be hundreds of megabytes. The facts are at its start and end.
    private static func gcode(_ url: URL) throws -> SlicedFile {
        guard let handle = try? FileHandle(forReadingFrom: url), let size = try? handle.seekToEnd() else { throw Problem.unreadable }
        defer { try? handle.close() }
        let part: UInt64 = 512 * 1024
        try handle.seek(toOffset: 0)
        var data = try handle.read(upToCount: Int(part)) ?? Data()
        if size > part {
            try handle.seek(toOffset: max(part, size - min(size, part)))
            data.append(try handle.readToEnd() ?? Data())
        }
        return SlicedFile.gcode(String(decoding: data, as: UTF8.self))
    }

    private static func archive(_ url: URL) throws -> SlicedFile {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), let zip = ZipArchive(data) else { throw Problem.unreadable }
        guard let entry = zip.entries.first(where: { $0.name == "Metadata/slice_info.config" }), entry.size < 5_000_000,
              let packed = zip.contents(of: entry), packed.count < 5_000_000 else { throw Problem.notSliced }
        let text = entry.isCompressed ? try? (Data(packed) as NSData).decompressed(using: .zlib) as Data : packed
        let plates = SlicedFile.sliceInfo(String(decoding: text ?? Data(), as: UTF8.self))
        guard !plates.isEmpty else { throw Problem.notSliced }
        return SlicedFile.sum(plates)
    }
}

extension SlicedFile {
    /// Hours with two decimals, as the forms show them.
    func hoursText(locale: Locale = .current) -> String? {
        seconds.map { DecimalInput.text(for: (Decimal($0) / 3600).rounded(toPlaces: 2), locale: locale) }
    }

    /// Fills the rows that are there and adds more when the file uses more materials.
    private func fill<Row>(_ rows: inout [Row], make: () -> Row, set: (inout Row, Filament) -> Void) {
        for (index, filament) in filaments.enumerated() {
            if !rows.indices.contains(index) { rows.append(make()) }
            set(&rows[index], filament)
        }
    }

    func apply(to draft: inout CalculatorDraft, name: String, locale: Locale = .current) {
        if draft.name.trimmed.isEmpty { draft.name = name }
        // A file is about everything on its plates, not about one piece.
        draft.basis = .wholeJob
        if let hours = hoursText(locale: locale) { draft.numbers[.printingHours] = hours }
        fill(&draft.materials, make: { CalculatorDraft.MaterialRow() }) { row, filament in
            row.usesOtherUnit = false
            row.amount = DecimalInput.text(for: filament.grams.rounded(toPlaces: 2), locale: locale)
            if row.source == .custom, row.name.isEmpty { row.name = filament.type ?? "" }
        }
        if filaments.isEmpty, let meters, !draft.materials.isEmpty {
            draft.materials[0].usesOtherUnit = true
            draft.materials[0].amount = DecimalInput.text(for: meters, locale: locale)
        }
    }

    func apply(to draft: inout JobDraft, name: String, locale: Locale = .current) {
        if draft.name.trimmed.isEmpty { draft.name = name }
        if let hours = hoursText(locale: locale) { draft.hours = hours }
        fill(&draft.materials, make: { MaterialAmountRow(materialID: nil) }) { row, filament in
            row.amount = DecimalInput.text(for: filament.grams.rounded(toPlaces: 2), locale: locale)
        }
    }
}
