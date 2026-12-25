import SwiftUI

/// A slide and a box together identify a field. Duplicating a slide can keep its boxes' IDs.
struct WordField: Hashable {
    var slide: UUID
    var box: UUID

    @MainActor func binding(in presentation: UUID, store: Store) -> Binding<String> {
        Binding(get: {
            guard let p = store.shown(presentation), let at = Store.place(of: slide, in: p) else { return "" }
            return p.groups[at.group].slides[at.slide].elements.first { $0.id == box }?.text ?? ""
        }, set: { text in write(text, in: presentation, held: true, store: store) })
    }

    /// Puts words in the box, keeping the look of the words that stay. `held`, the change waits for Save.
    @MainActor func write(_ text: String, in presentation: UUID, held: Bool, store: Store) {
        store.editSlide(slide, in: presentation, held: held) { s in
            guard let i = s.elements.firstIndex(where: { $0.id == box && $0.kind == .text }) else { return }
            let old = s.elements[i]
            if let spans = old.spans {
                s.elements[i].spans = RichText.reconcile(RichText.fit(spans, to: old.text), to: text)
            }
            s.elements[i].text = text
        }
    }
}

/// All the boxes in written order, once each even if an arrangement repeats a section. Editing
/// directly against the slide drafts keeps formatting, blank lines, media and notes intact.
struct EditorWords: View {
    var presentation: Presentation
    @Binding var groupID: UUID?
    @Binding var slideID: UUID?
    @FocusState private var focused: WordField?
    private let store = Store.shared

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(presentation.groups) { group in
                        ForEach(Array(group.slides.enumerated()), id: \.element.id) { index, slide in
                            row(slide, group: group, number: index + 1).id(slide.id)
                        }
                    }
                }
                .padding(16)
            }
            .onAppear { if let slideID { proxy.scrollTo(slideID, anchor: .center) } }
            .onChange(of: focused) { _, field in
                guard let field, let at = Store.place(of: field.slide, in: presentation) else { return }
                groupID = presentation.groups[at.group].id
                slideID = field.slide
            }
        }
    }

    private func row(_ slide: Slide, group: SlideGroup, number: Int) -> some View {
        let boxes = slide.elements.filter { $0.kind == .text }
        let title = SlideGroup.isPlain(group.name) ? "Slide \(number)" : "\(group.name) · Slide \(number)"
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(Signal.sans(12, .semibold)).foregroundStyle(slideID == slide.id ? Signal.accent : Signal.inkMuted)
                if store.holds(slide.id, in: presentation.id) {
                    Text("Not saved").font(Signal.sans(11)).foregroundStyle(Signal.warning)
                }
            }
            if boxes.isEmpty {
                Button("Add words") {
                    let element = SlideElement(text: "")
                    store.editSlide(slide.id, in: presentation.id, held: true) { $0.elements.append(element) }
                    focused = WordField(slide: slide.id, box: element.id)
                }.help("Add a text box")
            }
            ForEach(Array(boxes.enumerated()), id: \.element.id) { index, box in
                let field = WordField(slide: slide.id, box: box.id)
                // The measured copy grows with the words. Return inserts a line inside the same box.
                Text(box.text + "\n ").font(Signal.sans(16))
                    .hidden().accessibilityHidden(true).allowsHitTesting(false)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 13).padding(.vertical, 8)
                    .overlay {
                        TextEditor(text: field.binding(in: presentation.id, store: store))
                            .scrollContentBackground(.hidden).font(Signal.sans(16))
                            .focused($focused, equals: field)
                            .accessibilityLabel("\(title), text box \(index + 1)")
                            .padding(8)
                    }
                    .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
                    .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(focused == field ? Signal.accent : Signal.line))
            }
        }
    }
}
