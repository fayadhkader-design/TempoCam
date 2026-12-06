import SwiftData
import SwiftUI

struct PieceEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var existingPiece: PracticePiece?

    @State private var title: String
    @State private var artist: String
    @State private var instrument: InstrumentCategory
    @State private var currentBPM: Int
    @State private var targetBPM: Int
    @State private var lyricsOrNotes: String

    init(existingPiece: PracticePiece? = nil) {
        self.existingPiece = existingPiece
        _title = State(initialValue: existingPiece?.title ?? "")
        _artist = State(initialValue: existingPiece?.artistOrComposer ?? "")
        _instrument = State(initialValue: existingPiece?.instrument ?? .guitar)
        _currentBPM = State(initialValue: existingPiece?.currentBPM ?? AppConstants.Audio.defaultBPM)
        _targetBPM = State(initialValue: existingPiece?.targetBPM ?? 120)
        _lyricsOrNotes = State(initialValue: existingPiece?.lyricsOrNotes ?? "")
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Piece") {
                    TextField("Song or piece name", text: $title)
                        .font(TempoType.body)

                    TextField("Artist or composer (optional)", text: $artist)
                        .font(TempoType.body)

                    Picker("Instrument", selection: $instrument) {
                        ForEach(InstrumentCategory.allCases) { item in
                            Label(item.rawValue, systemImage: item.symbolName)
                                .tag(item)
                        }
                    }
                }

                Section("Tempo") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Starting pace")
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.textSecondary)
                        TactileBPMDial(bpm: $currentBPM)
                    }
                    .padding(.vertical, 4)

                    Stepper(value: $targetBPM, in: AppConstants.Audio.minBPM...AppConstants.Audio.maxBPM, step: 4) {
                        HStack {
                            Text("Target tempo")
                            Spacer()
                            Text("\(targetBPM) BPM")
                                .font(TempoType.metricCompact)
                                .foregroundStyle(TempoTheme.textSecondary)
                        }
                    }
                }

                Section {
                    TextEditor(text: $lyricsOrNotes)
                        .font(TempoType.body)
                        .frame(minHeight: 110)
                } header: {
                    Text("Lyrics or chord cues")
                } footer: {
                    Text("Shown as a scrolling teleprompter inside Singing Mode.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(TempoTheme.canvas)
            .navigationTitle(existingPiece == nil ? "New Piece" : "Edit Piece")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
        }
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLyrics = lyricsOrNotes.trimmingCharacters(in: .whitespacesAndNewlines)

        if let existing = existingPiece {
            existing.title = trimmedTitle
            existing.artistOrComposer = trimmedArtist
            existing.instrument = instrument
            existing.currentBPM = currentBPM
            existing.targetBPM = targetBPM
            existing.lyricsOrNotes = trimmedLyrics
        } else {
            let piece = PracticePiece(
                title: trimmedTitle,
                artistOrComposer: trimmedArtist,
                instrument: instrument,
                startingBPM: currentBPM,
                currentBPM: currentBPM,
                targetBPM: targetBPM,
                lyricsOrNotes: trimmedLyrics
            )
            modelContext.insert(piece)
        }
        HapticsManager.clapMarked()
    }
}
