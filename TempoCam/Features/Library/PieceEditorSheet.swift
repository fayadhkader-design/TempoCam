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
    @State private var showMoreOptions: Bool

    init(existingPiece: PracticePiece? = nil) {
        self.existingPiece = existingPiece
        _title = State(initialValue: existingPiece?.title ?? "")
        _artist = State(initialValue: existingPiece?.artistOrComposer ?? "")
        _instrument = State(initialValue: existingPiece?.instrument ?? .guitar)
        _currentBPM = State(initialValue: existingPiece?.currentBPM ?? AppConstants.Audio.defaultBPM)
        _targetBPM = State(initialValue: existingPiece?.targetBPM ?? 120)
        _lyricsOrNotes = State(initialValue: existingPiece?.lyricsOrNotes ?? "")
        _showMoreOptions = State(initialValue: existingPiece != nil)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Song or piece name", text: $title)
                        .font(TempoType.body)

                    Picker("Instrument", selection: $instrument) {
                        ForEach(InstrumentCategory.allCases) { item in
                            Label(item.rawValue, systemImage: item.symbolName)
                                .tag(item)
                        }
                    }
                }

                Section {
                    DisclosureGroup("Tempo, artist & lyrics", isExpanded: $showMoreOptions) {
                        TextField("Artist (optional)", text: $artist)
                            .font(TempoType.body)

                        Stepper(value: $currentBPM, in: AppConstants.Audio.minBPM...AppConstants.Audio.maxBPM, step: 2) {
                            HStack {
                                Text("Tempo")
                                Spacer()
                                Text("\(currentBPM) BPM")
                                    .font(TempoType.metricCompact)
                                    .foregroundStyle(TempoTheme.textSecondary)
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Lyrics or notes")
                                .font(TempoType.caption)
                                .foregroundStyle(TempoTheme.textSecondary)
                            TextEditor(text: $lyricsOrNotes)
                                .font(TempoType.body)
                                .frame(minHeight: 96)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TempoTheme.canvas)
            .navigationTitle(existingPiece == nil ? "New Song" : "Edit Song")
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
            existing.targetBPM = max(currentBPM, targetBPM)
            existing.lyricsOrNotes = trimmedLyrics
        } else {
            let piece = PracticePiece(
                title: trimmedTitle,
                artistOrComposer: trimmedArtist,
                instrument: instrument,
                startingBPM: currentBPM,
                currentBPM: currentBPM,
                targetBPM: min(AppConstants.Audio.maxBPM, currentBPM + 16),
                lyricsOrNotes: trimmedLyrics
            )
            modelContext.insert(piece)
        }
        HapticsManager.clapMarked()
    }
}
