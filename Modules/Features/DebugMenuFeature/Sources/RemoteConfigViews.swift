import ComposableArchitecture
import SpacelyCore
import SwiftUI

struct RemoteConfigListView: View {
    @Bindable
    var store: StoreOf<RemoteConfigListFeature>

    var body: some View {
        List {
            ForEach(store.keys) { key in
                let resolved = store.snapshot.resolved(key)
                NavigationLink(
                    state: DebugMenuFeature.Path.State.remoteConfigKey(RemoteConfigKeyFeature.State(name: key.name))
                ) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(verbatim: key.name)
                                .font(.body.monospaced())
                            if resolved.source == .override {
                                Image(systemName: "pencil.circle.fill")
                                    .foregroundStyle(.orange)
                                    .accessibilityLabel(Text("Переопределено", bundle: .module))
                            }
                        }
                        Text(verbatim: resolved.text)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                // A link in a list is one element: tests read the value from it.
                .accessibilityValue(Text(verbatim: resolved.text))
                .accessibilityIdentifier("remoteConfig.key.\(key.name)")
            }
        }
        .overlay {
            if store.keys.isEmpty {
                ContentUnavailableView.search(text: store.query)
            }
        }
        .searchable(text: $store.query)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle(Text(verbatim: "Remote Config"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct RemoteConfigKeyView: View {
    @Bindable
    var store: StoreOf<RemoteConfigKeyFeature>

    var body: some View {
        Form {
            if let key = store.descriptor {
                valuesSection(key)
                overrideSection(key)
            } else {
                Text("Такого параметра нет в RemoteConfigKeys", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        }
        .textSelection(.enabled)
        .navigationTitle(Text(verbatim: store.name))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func valuesSection(_ key: RemoteConfigKeyDescriptor) -> some View {
        let resolved = store.snapshot.resolved(key)
        let remote = store.snapshot.remote[key.name]
        return Section {
            valueRow("current", Text("Сейчас", bundle: .module), text: resolved.text, kind: key.kind) {
                switch resolved.source {
                case .override: Text("переопределено", bundle: .module)
                case .remote: Text(verbatim: "Firebase")
                case .defaultValue: Text("по умолчанию", bundle: .module)
                }
            }
            valueRow("remote", Text(verbatim: "Firebase"), text: remote ?? "—", kind: key.kind) {
                if let remote, !key.isValid(remote) {
                    Text("не подходит по типу, не используется", bundle: .module)
                        .foregroundStyle(.red)
                }
            }
            valueRow("default", Text("По умолчанию", bundle: .module), text: key.defaultValue, kind: key.kind) {
                EmptyView()
            }
        } header: {
            Text("Значения", bundle: .module)
        } footer: {
            Text("Тип: \(Text(Self.kindName(key.kind)))", bundle: .module)
        }
    }

    @ViewBuilder
    private func overrideSection(_ key: RemoteConfigKeyDescriptor) -> some View {
        Section {
            switch key.kind {
            case .bool:
                Picker(selection: boolOverride) {
                    Text("Нет", bundle: .module).tag(Bool?.none)
                    Text(verbatim: "false").tag(Bool?.some(false))
                    Text(verbatim: "true").tag(Bool?.some(true))
                } label: {
                    Text("Переопределение", bundle: .module)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("remoteConfigKey.bool")
            case .json:
                TextEditor(text: $store.draft)
                    .font(.footnote.monospaced())
                    .frame(minHeight: 160)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("remoteConfigKey.draft")
                applyButton
            case .string, .integer, .decimal:
                TextField(text: $store.draft) {
                    Text("Значение", bundle: .module)
                }
                .font(.body.monospaced())
                .keyboardType(key.kind == .string ? .default : .numbersAndPunctuation)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .onSubmit { store.send(.applyButtonTapped) }
                .accessibilityIdentifier("remoteConfigKey.draft")
                applyButton
            }
            if let error = store.draftError {
                Text(Self.message(for: error))
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("remoteConfigKey.error")
            }
            if store.override != nil {
                Button(role: .destructive) {
                    store.send(.removeOverrideButtonTapped)
                } label: {
                    Text("Убрать переопределение", bundle: .module)
                }
                .accessibilityIdentifier("remoteConfigKey.removeOverride")
            }
        } header: {
            Text("Переопределение", bundle: .module)
        } footer: {
            Text(
                "Действует сразу и сохраняется между запусками. В сборке для App Store переопределений нет.",
                bundle: .module)
        }
    }

    private var applyButton: some View {
        Button {
            store.send(.applyButtonTapped)
        } label: {
            Text("Применить", bundle: .module)
        }
        .accessibilityIdentifier("remoteConfigKey.apply")
    }

    private var boolOverride: Binding<Bool?> {
        Binding {
            store.override.flatMap(Bool.init(remoteConfigString:))
        } set: { value in
            store.send(.boolOverrideSelected(value))
        }
    }

    private func valueRow(
        _ id: String, _ title: Text, text: String, kind: RemoteConfigValueKind, @ViewBuilder note: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if kind == .json {
                title
                Text(verbatim: RemoteConfigKeyFeature.State.editable(text, kind: kind))
                    .font(.footnote.monospaced())
            } else {
                LabeledContent {
                    Text(verbatim: text)
                        .monospaced()
                } label: {
                    title
                }
            }
            note()
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: text))
        .accessibilityIdentifier("remoteConfigKey.\(id)")
    }

    private static func kindName(_ kind: RemoteConfigValueKind) -> LocalizedStringResource {
        switch kind {
        case .bool: LocalizedStringResource("логическое значение", bundle: .module)
        case .string: LocalizedStringResource("строка", bundle: .module)
        case .integer: LocalizedStringResource("целое число", bundle: .module)
        case .decimal: LocalizedStringResource("дробное число", bundle: .module)
        case .json: LocalizedStringResource("JSON (Codable)", bundle: .module)
        }
    }

    private static func message(for error: RemoteConfigValueError) -> LocalizedStringResource {
        switch error.kind {
        case .bool: LocalizedStringResource("Нужно true или false", bundle: .module)
        case .integer: LocalizedStringResource("Нужно целое число", bundle: .module)
        case .decimal: LocalizedStringResource("Нужно число", bundle: .module)
        case .string, .json: LocalizedStringResource("JSON не подходит: \(error.details ?? "")", bundle: .module)
        }
    }
}
