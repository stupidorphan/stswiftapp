import SwiftUI

/// Settings for Guided Generations.
struct GuidedSettingsView: View {
    @Bindable private var settings = GuidedSettings.shared

    var body: some View {
        Form {
            Section {
                Toggle("Thoughts", isOn: $settings.values.autoThinking)
                Toggle("Clothing", isOn: $settings.values.autoClothes)
                Toggle("State", isOn: $settings.values.autoState)
            } header: {
                Text("Refresh Before Every Reply")
            } footer: {
                Text("Rewrites these guides before each reply or swipe. Each one is an extra request to your API, so replies take longer.")
            }

            Section("Impersonation") {
                Toggle("1st Person", isOn: $settings.values.showImpersonate1st)
                Toggle("2nd Person", isOn: $settings.values.showImpersonate2nd)
                Toggle("3rd Person", isOn: $settings.values.showImpersonate3rd)
            }

            Section {
                Picker("Send Directions As", selection: $settings.values.guidanceRole) {
                    ForEach(GuideRole.allCases) { Text($0.title).tag($0) }
                }
                Stepper("New Guides: \(settings.values.guideDepth) Messages From the End",
                        value: $settings.values.guideDepth, in: 0...20)
            } header: {
                Text("Placement")
            } footer: {
                Text("Directions for a guided reply, swipe or continue go right after the last message. Persistent guides go the chosen number of messages from the end.")
            }

            Section {
                ForEach(GuidedPrompt.allCases) { prompt in
                    NavigationLink {
                        GuidedPromptEditor(prompt: prompt)
                    } label: {
                        HStack {
                            Text(prompt.title)
                            Spacer()
                            if settings.isCustomized(prompt) {
                                Text("Edited").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("Prompts")
            } footer: {
                Text("{{input}} is the text in the message box, {{message}} the message being corrected. {{user}} and {{char}} work as usual.")
            }
        }
        .navigationTitle("Guided Generations")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct GuidedPromptEditor: View {
    let prompt: GuidedPrompt
    @State private var text = ""
    private var settings: GuidedSettings { .shared }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 220)
                    .font(.callout.monospaced())
            }
            Section {
                Button("Reset to Default") { text = prompt.defaultText }
                    .disabled(text == prompt.defaultText)
            }
        }
        .navigationTitle(prompt.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { text = settings.prompt(prompt) }
        .onChange(of: text) { _, newValue in settings.setPrompt(prompt, to: newValue) }
    }
}
