import SwiftUI

struct NotesView: View {
    @Environment(NotesCoordinator.self) private var notes

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        // The band above is the title bar; AppKit must not inset the content a second time.
        .ignoresSafeArea()
        .onChange(of: notes.showsFormattingBar && notes.hasActiveNote) { _, shown in
            if !shown { notes.closeBarMenu() }
        }
    }

    /// The hosting view hides the real title bar, so this band drags the window itself.
    private var titleBar: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .overlay { NoteTitlebarDragRegion(onDoubleClick: notes.moveToTopRight) }
            NoteTitlebarActions()
        }
        .frame(height: Theme.Size.noteTitlebar)
        .overlay { title }
        // The window's corner clips the top-left, so the name goes at the bottom.
        .layoutOutline("titleBar", label: .bottomLeading)
    }

    private var title: some View {
        Text(notes.activeTitle)
            .font(Theme.Typography.noteTitle)
            .lineLimit(1)
            .truncationMode(.tail)
            .layoutOutline("title", label: .below)
            .padding(.horizontal, Theme.Size.noteTitleInset)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var content: some View {
        if notes.hasActiveNote {
            editorSurface
        } else {
            emptyState
        }
    }

    private var editorSurface: some View {
        VStack(spacing: 0) {
            NoteEditorView(
                input: notes.editorInput,
                noteFolder: notes.activeFolderURL,
                fonts: notes.fonts,
                highlight: notes.highlightColor,
                accent: notes.accentColor,
                onSourceChange: notes.updateSource,
                onCharacterCountChange: notes.updateCharacterCount,
                onFormattingChange: notes.updateFormatting,
                onImportFiles: notes.importAssets,
                onReady: notes.editorReady
            )
            .layoutOutline("NoteEditorView")
            if notes.showsFormattingBar {
                formattingBand
            } else {
                footer
            }
        }
    }

    /// The count hides first, and the band keeps the offered width so the bar never widens a note.
    private var formattingBand: some View {
        HStack(spacing: Theme.Spacing.md) {
            ViewThatFits(in: .horizontal) {
                characterCount
                Color.clear.frame(width: 0, height: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NoteFormattingBar()
                .fixedSize()
                .layoutOutline("NoteFormattingBar", label: .before)
        }
        .padding(.leading, Theme.Size.noteBandInset)
        .padding(.trailing, Theme.Spacing.md)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
        .frame(height: Theme.Size.bottomBarHeight)
        .layoutOutline("formattingBand")
    }

    private var emptyState: some View {
        VStack(spacing: Theme.Spacing.lg) {
            SymbolImage(name: "text.page", size: Theme.Size.noteEmptyGlyph)
                .foregroundStyle(Theme.Colors.textTertiary)
            Text("No Notes")
                .font(Theme.Typography.rowTitle)
                .foregroundStyle(Theme.Colors.textSecondary)
            Button("Create Note", action: notes.createNote)
                .buttonStyle(.plain)
                .font(Theme.Typography.bar)
                .padding(.horizontal, Theme.Spacing.xl)
                .frame(height: Theme.Size.barButtonHeight)
                .frosted(in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .layoutOutline("emptyState")
    }

    private var footer: some View {
        characterCount
            .frame(maxWidth: .infinity)
            .frame(height: Theme.Size.noteFooterHeight)
            .layoutOutline("footer")
    }

    private var characterCount: some View {
        Text(notes.characterCountLabel)
            .font(Theme.Typography.rowTrailing)
            .foregroundStyle(Theme.Colors.textTertiary)
            .lineLimit(1)
            .accessibilityLabel("\(notes.characterCountLabel) in this note")
            .layoutOutline("characterCount", label: .after)
    }
}

private struct NoteTitlebarDragRegion: NSViewRepresentable {
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> NoteTitlebarDragView {
        let view = NoteTitlebarDragView()
        view.onDoubleClick = onDoubleClick
        return view
    }
    func updateNSView(_ view: NoteTitlebarDragView, context: Context) {
        view.onDoubleClick = onDoubleClick
    }
}

private final class NoteTitlebarDragView: NSView {
    var onDoubleClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        window?.performDrag(with: event)
    }
}

/// The title bar's trailing controls: one glass capsule of glyph buttons.
private struct NoteTitlebarActions: View {
    @Environment(NotesCoordinator.self) private var notes

    var body: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            action("plus", "Create Note", "Create Note  ⌘N", notes.createNote)
            action("rectangle.stack", "Browse Notes", "Browse Notes  ⌘P", notes.searchNotes)
            action("clock.arrow.circlepath", "Version History", "Version History  ⌥⌘Y", notes.browseHistory)
                .disabled(!notes.hasActiveNote)
        }
        .padding(Theme.Spacing.xs)
        .frosted(in: Capsule())
        .layoutOutline("NoteTitlebarActions", label: .beforeTop)
        .padding(.trailing, Theme.Spacing.md)
    }

    private func action(
        _ symbol: String,
        _ label: String,
        _ help: String,
        _ perform: @escaping () -> Void
    ) -> some View {
        BarButton(action: perform) {
            SymbolImage(name: symbol, size: Theme.Size.noteGlyph)
        }
        .accessibilityLabel(label)
        .help(help)
    }
}
