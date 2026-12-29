import SwiftUI
import TesseraeKit

struct DashboardDetailForm<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    Form(content: content)
      .tesseraeSettingsLayout()
      .tesseraeScreenBackground()
  }
}

struct DashboardDetailPreview<Artwork: View, Action: View>: View {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @ViewBuilder let artwork: () -> Artwork
  @ViewBuilder let action: () -> Action

  var body: some View {
    artwork()
      .previewDestination()
      .frame(maxWidth: .infinity)
      .frame(height: horizontalSizeClass == .compact ? 212 : 260)
      .overlay(alignment: .topTrailing, content: action)
      .listRowInsets(EdgeInsets())
      .listRowBackground(Color.clear)
  }
}

struct DashboardDetailPushButton: View {
  let identifier: String
  var isDisabled = false
  let push: () -> Void

  var body: some View {
    Button(action: push) {
      Label("Push", systemImage: "paperplane.fill")
        .tesseraeIconActionLabel()
        .background(.regularMaterial, in: Circle())
        .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
    }
    .buttonStyle(.plain)
    .disabled(isDisabled)
    .accessibilityIdentifier(identifier)
    .padding(10)
  }
}

struct DashboardSettingsView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let route: DashboardSettingsRoute
  let previewTransition: PreviewTransition

  private struct PreviewRequest: Equatable {
    let generation: Int
    let deviceID: String?
  }

  private var dashboardID: String { route.dashboardID }
  @ScaledMetric(relativeTo: .body) private var numberFieldWidth: CGFloat = 90
  @State private var draft: DashboardSettingsDraft?
  @State private var isLoading = false
  @State private var showsLoadingIndicator = false
  @State private var isSaving = false
  @State private var error: String?
  @State private var fieldErrors: [String: String] = [:]
  @State private var conflict = false
  @State private var confirmDiscard = false
  @State private var discardForReload = false
  @State private var pushTarget: DashboardSummary?
  @State private var saved = false
  @State private var numberText: [String: String] = [:]
  @State private var writeDenied = false
  @State private var choosingIcon = false
  @FocusState private var editingName: Bool

  private var dashboard: DashboardSummary? { model.dashboards.first { $0.id == dashboardID } }
  private var dirty: Bool { draft?.hasChanges == true }
  private var canSave: Bool { draft?.hasSavableChanges == true }
  private var canEdit: Bool {
    draft?.original.canEdit == true && !isSaving && !isLoading && !writeDenied
  }
  private var previewDisplay: DisplaySummary? {
    guard let dashboard else { return nil }
    if let id = route.previewDeviceID, dashboard.deviceIDs.contains(id),
       let source = model.displays.first(where: { $0.id == id }) {
      return source
    }
    return dashboard.deviceIDs.lazy.compactMap { id in
      model.displays.first { $0.id == id }
    }.first
  }
  private var previewDeviceID: String? { previewDisplay?.id ?? dashboard?.deviceIDs.first }
  private var webURL: URL? {
    guard let base = model.activeInstance?.baseURL else { return nil }
    return dashboardWebURL(draft?.original.webURL ?? dashboard?.webURL, relativeTo: base)
  }

  var body: some View {
    let request = PreviewRequest(generation: model.previewGeneration, deviceID: previewDeviceID)
    DashboardDetailForm {
      overview
      if isLoading && draft == nil {
        // Keep the preview stationary and avoid flashing a spinner on a fast response.
        Color.clear
          .frame(height: 100)
          .listRowBackground(Color.clear)
          .overlay { if showsLoadingIndicator { ProgressView() } }
          .task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            showsLoadingIndicator = true
          }
      }
      if let error {
        TesseraeSettingsSection {
          Text(error).foregroundStyle(.red).accessibilityIdentifier("dashboard-settings-error")
          if conflict {
            Text("This Dashboard changed elsewhere. Reload its settings before saving again.")
          }
          Button("Reload Settings") { requestReload() }
        }
      }
      if let current = draft {
        if !current.original.canEdit || writeDenied {
          TesseraeSettingsSection {
            Text(
              "Editing requires permission in Tesserae Settings. Grant Dashboard editing to this app, then reload."
            )
            Button("Reload Settings") { requestReload() }
          }
        }
        if dirty && !canSave {
          TesseraeSettingsSection {
            Text("Some changes are hidden by the current options. Show those settings to save them, or discard changes when leaving.")
              .foregroundStyle(.secondary)
          }
        }
        generalSettings.disabled(!canEdit)
        configurationSettings
        preferences
      } else if !model.supportsDashboardSettings {
        TesseraeSettingsSection {
          Text(
            "This server does not support native Dashboard settings yet. Open this Dashboard in Tesserae to edit it."
          )
        }
      }
    }
    .previewNavigationTransition(sourceID: route.source, in: previewTransition)
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(dashboard?.name ?? String(localized: "Dashboard Settings"))
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(dirty || isSaving)
    .navigationDestination(isPresented: $choosingIcon) {
      DashboardIconPicker(selection: settingText("icon"))
    }
    .toolbar {
      if dirty || isSaving {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            discardForReload = false
            confirmDiscard = true
          } label: {
            Label("Back", systemImage: "chevron.left")
              .labelStyle(.iconOnly)
          }.disabled(isSaving)
        }
      }
      TesseraeToolbarActions {
        Menu {
          Button("Reload Settings", systemImage: "arrow.clockwise") { requestReload() }
            .disabled(isSaving || isLoading)
          if let webURL {
            Link(destination: webURL) { Label("Open in Tesserae", systemImage: "safari") }
          }
        } label: {
          Label("More", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("dashboard-settings-more")
        if draft?.original.canEdit == true {
          Button {
            Task { await save() }
          } label: {
            if isSaving {
              ProgressView().accessibilityLabel("Save")
            } else {
              Label("Save", systemImage: "checkmark").labelStyle(.iconOnly)
            }
          }
          .accessibilityLabel("Save")
          .disabled(!canSave || !canEdit || conflict)
          .accessibilityIdentifier("dashboard-settings-save")
        }
      }
    }
    .alert("Discard Changes?", isPresented: $confirmDiscard) {
      Button("Discard Changes", role: .destructive) {
        if discardForReload { Task { await load() } } else { dismiss() }
      }
      Button("Keep Editing", role: .cancel) {}
    } message: {
      Text("Your changes haven’t been saved.")
    }
    .sheet(item: $pushTarget) { target in
      DashboardPreviewActionSheet(
        dashboardID: target.id, dashboardName: target.name,
        previewDeviceID: previewDeviceID, displays: model.sortedDisplays,
        initialDeviceIDs: Set(target.deviceIDs), showsDisplayPicker: true, action: .push(target))
    }
    .task { if draft == nil { await load() } }
    .task(id: request) {
      await model.loadDashboardPreview(id: dashboardID, deviceID: request.deviceID)
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active && !dirty && !isSaving { Task { await load() } }
    }
    .refreshable { requestReload() }
    .onChange(of: dirty) { _, changed in if changed { saved = false } }
    .accessibilityIdentifier("dashboard-settings-detail")
  }

  private var overview: some View {
    TesseraeSettingsSection {
      if let dashboard {
        let display = previewDisplay
        DashboardDetailPreview {
          PreviewArtwork(
            state: model.dashboardPreview(for: dashboard, deviceID: previewDeviceID),
            placeholderSystemName: "rectangle", placeholderLabel: "Dashboard preview placeholder",
            imageLabel: "Dashboard preview", accessibilityIdentifier: "dashboard-settings-preview"
          )
          .aspectRatio(display.map { CGFloat($0.panel.width) / CGFloat(max(1, $0.panel.height)) },
                       contentMode: .fit)
        } action: {
          DashboardDetailPushButton(
            identifier: "dashboard-settings-push",
            isDisabled: dirty || isSaving || model.activeOperationIDs.contains(dashboard.id)
          ) {
            pushTarget = dashboard
          }
        }
        .listRowSeparator(.hidden)
        if let display, dashboard.deviceIDs.count > 1 {
          let caption = Text("Preview · \(display.name)")
          Label { caption } icon: { Image(systemName: "display") }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(caption)
            .accessibilityIdentifier("dashboard-settings-preview-display")
        }
      }
      if saved { Label("Settings saved", systemImage: "checkmark.circle").foregroundStyle(.green) }
    } footer: {
      if dirty { Text("Save your changes before pushing.") }
    }
  }

  private var displaysSummary: String? {
    guard case .array(let ids) = draft?.settings["device_ids"] else { return nil }
    if ids.isEmpty { return String(localized: "None selected") }
    if ids.count == 1 {
      return model.sortedDisplays.first { .string($0.id) == ids[0] }?.name
        ?? String(localized: "Unavailable display")
    }
    return String(localized: "\(ids.count) displays")
  }

  private var cadenceSummary: String? {
    guard case .number(let minutes) = draft?.settings["refresh_minutes"],
      let value = Int(exactly: minutes), value >= 0 else { return nil }
    return value == 0 ? String(localized: "On push only") : String(localized: "\(value) min")
  }

  private var themeSummary: String? {
    guard let draft, let theme = draft.settings["theme"], theme != .null else { return nil }
    return draft.original.options["themes"]?.first { $0.value == theme }?.label ?? theme.settingText
  }

  private var preferences: some View {
    TesseraeSettingsSection("Preferences") {
      NavigationLink {
        Form { displaySettings.disabled(!canEdit) }
          .tesseraeSettingsLayout()
          .tesseraeScreenBackground()
          .navigationTitle("Displays").navigationBarTitleDisplayMode(.inline)
      } label: {
        TesseraeSettingsLabel(title: "Displays", symbol: "display", value: displaysSummary)
      }
      .accessibilityIdentifier("dashboard-settings-displays")
      NavigationLink {
        Form { cadenceSettings.disabled(!canEdit) }
          .tesseraeSettingsLayout()
          .tesseraeScreenBackground()
          .navigationTitle("Updates").navigationBarTitleDisplayMode(.inline)
      } label: {
        TesseraeSettingsLabel(title: "Updates", symbol: "arrow.triangle.2.circlepath", value: cadenceSummary)
      }
      .accessibilityIdentifier("dashboard-settings-updates")
      NavigationLink {
        Form { appearanceSettings.disabled(!canEdit) }
          .tesseraeSettingsLayout()
          .tesseraeScreenBackground()
          .navigationTitle("Appearance").navigationBarTitleDisplayMode(.inline)
      } label: {
        TesseraeSettingsLabel(title: "Appearance", symbol: "paintpalette", value: themeSummary)
      }
      .accessibilityIdentifier("dashboard-settings-appearance")
    }
  }

  @ViewBuilder private var configurationSettings: some View {
    if let binding = Binding($draft) {
      let current = binding.wrappedValue
      if !current.original.displayInputs.isEmpty {
        TesseraeSettingsSection("Dashboard Configuration") {
          ForEach(current.original.displayInputs.filter { current.isVisible($0) }) { input in
            DashboardSettingsField(
              dashboardID: dashboardID, input: input, draft: binding,
              component: false, canEdit: canEdit,
              error: fieldErrors["inputs.\(input.name)"]
                ?? input.fieldID.flatMap { fieldErrors["reset_fields.\($0)"] }, webURL: webURL
            )
            .id("\(input.id)|\(current.original.revision)")
          }
        }
      }
      TesseraeSettingsSection {
        ForEach(current.original.components) { component in
          NavigationLink {
            DashboardComponentSettingsView(
              dashboardID: dashboardID, component: component, draft: binding,
              canEdit: canEdit, fieldErrors: fieldErrors, webURL: webURL)
          } label: {
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 3) {
                Text(component.label)
                if !component.available {
                  Text("Component unavailable").font(.caption).foregroundStyle(.secondary)
                } else if let detail = component.sourceName ?? component.fragment, !detail.isEmpty {
                  Text(detail).font(.caption).foregroundStyle(.secondary)
                }
              }
              Spacer(minLength: 0)
              if component.fields.contains(where: { field in
                guard let id = field.fieldID else { return false }
                return fieldErrors["component_values.\(id)"] != nil
                  || fieldErrors["reset_fields.\(id)"] != nil
              }) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                  .accessibilityLabel("Review this component’s settings")
              } else if component.fields.contains(where: {
                current.hasChanges(for: $0, component: true)
              }) {
                Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(.tint)
                  .accessibilityLabel("Unsaved changes")
              }
            }
          }
          .accessibilityIdentifier("dashboard-component-\(component.id)")
        }
        if current.original.components.isEmpty && current.original.displayInputs.isEmpty {
          Text(
            LocalizedStringKey(
              model.supportsDashboardComponentSettings
                ? "This Dashboard has no editable content fields. Open the web editor for layout or code changes."
                : "This server has no Dashboard-level fields for this page. Component settings require a newer server."
            )
          )
          .foregroundStyle(.secondary)
        }
      } header: {
        Text("Components")
      }
    }
  }

  private var generalSettings: some View {
    TesseraeSettingsSection {
      HStack(spacing: 8) {
        Button {
          choosingIcon = true
        } label: {
          PhosphorIcon(name: draft?.settings["icon"]?.settingText, size: 24)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Icon")
        .accessibilityValue(
          DashboardIconPicker.label(for: draft?.settings["icon"]?.settingText ?? "")
        )
        .accessibilityIdentifier("dashboard-settings-icon")

        TextField("Name", text: settingText("name"))
          .font(.headline)
          .focused($editingName)
          .accessibilityIdentifier("dashboard-settings-name")
        if canEdit && !editingName {
          Button {
            editingName = true
          } label: {
            Image(systemName: "pencil")
              .foregroundStyle(.secondary)
              .frame(minWidth: 44, minHeight: 44)
              .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Edit Name")
          .accessibilityIdentifier("dashboard-edit-name")
        }
      }
      fieldError("settings.name")
      fieldError("settings.icon")
    }
  }

  private var displaySettings: some View {
    TesseraeSettingsSection("Displays") {
      ForEach(model.sortedDisplays) { display in
        Toggle(
          display.name,
          isOn: Binding(
            get: {
              if case .array(let ids) = draft?.settings["device_ids"] {
                return ids.contains(.string(display.id))
              }
              return false
            },
            set: { selected in
              var ids: [DashboardSettingValue] =
                if case .array(let values) = draft?.settings["device_ids"] { values } else { [] }
              ids.removeAll { $0 == .string(display.id) }
              if selected { ids.append(.string(display.id)) }
              draft?.settings["device_ids"] = .array(ids)
            }))
        .toggleStyle(TesseraeSettingsSelectionStyle())
      }
      if case .array(let ids) = draft?.settings["device_ids"] {
        ForEach(
          ids.filter { value in !model.displays.contains { .string($0.id) == value } }, id: \.self
        ) { value in
          HStack {
            LabeledContent("Unavailable display", value: value.settingText)
            Button {
              draft?.settings["device_ids"] = .array(ids.filter { $0 != value })
            } label: {
              Image(systemName: "minus.circle")
            }.accessibilityLabel("Remove unavailable display")
          }
        }
      }
      fieldError("settings.device_ids")
    }
  }

  private var cadenceSettings: some View {
    TesseraeSettingsSection {
      intervalField("refresh_minutes", title: "Content update interval (minutes)", placeholder: "0")
      fieldError("settings.refresh_minutes")
      intervalField(
        "sleep_interval_s", title: "Wake interval (seconds)", placeholder: "Default", nullable: true
      )
      fieldError("settings.sleep_interval_s")
    } header: {
      Text("Updates")
    } footer: {
      Text(
        "0 updates only on push. An empty wake interval uses the display’s default."
      )
    }
  }

  private func intervalField(
    _ key: String, title: LocalizedStringKey, placeholder: LocalizedStringKey,
    nullable: Bool = false
  ) -> some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
    return layout {
      Text(title).frame(maxWidth: .infinity, alignment: .leading)
      TextField(placeholder, text: settingText(key, number: true, nullable: nullable))
        .keyboardType(.numberPad)
        .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
        .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : numberFieldWidth)
        .accessibilityLabel(title)
        .accessibilityIdentifier(
          key == "refresh_minutes"
            ? "dashboard-settings-refresh-minutes" : "dashboard-settings-wake-seconds")
    }
  }

  private var appearanceSettings: some View {
    TesseraeSettingsSection("Appearance") {
      appearancePicker("theme", title: "Theme", options: "themes")
      appearancePicker("style", title: "Style", options: "styles")
      appearancePicker("font", title: "Font", options: "fonts", nullable: true)
    }
  }

  private func appearancePicker(
    _ key: String, title: LocalizedStringKey, options: String, nullable: Bool = false
  ) -> some View {
    let choices = draft?.original.options[options] ?? []
    let selected = draft?.settings[key] ?? .null
    return Group {
      Picker(
        title,
        selection: Binding(
          get: { draft?.settings[key] ?? .null }, set: { draft?.settings[key] = $0 })
      ) {
        if nullable { Text("Default").tag(DashboardSettingValue.null) }
        ForEach(choices, id: \.value) { choice in Text(choice.label).tag(choice.value) }
        if !choices.contains(where: { $0.value == selected }), selected != .null {
          Text(selected.settingText).tag(selected)
        }
      }
      fieldError("settings.\(key)")
    }
  }

  private func settingText(_ key: String, number: Bool = false, nullable: Bool = false) -> Binding<
    String
  > {
    Binding(
      get: { numberText[key] ?? draft?.settings[key]?.settingText ?? "" },
      set: { value in
        if number { numberText[key] = value }
        if nullable && value.isEmpty {
          draft?.settings[key] = .null
        } else if number, let parsed = Double(value), parsed.isFinite {
          draft?.settings[key] = .number(parsed)
        } else {
          draft?.settings[key] = .string(value)
        }
      })
  }
  @ViewBuilder private func fieldError(_ key: String) -> some View {
    if let message = fieldErrors[key] { Text(message).font(.caption).foregroundStyle(.red) }
  }
  private func requestReload() {
    guard !isSaving, !isLoading else { return }
    if dirty {
      discardForReload = true
      confirmDiscard = true
    } else {
      Task { await load() }
    }
  }
  private func load() async {
    guard model.supportsDashboardSettings, !isLoading else { return }
    isLoading = true
    defer {
      isLoading = false
      showsLoadingIndicator = false
    }
    do {
      let settings = try await model.fetchDashboardSettings(dashboardID)
      try Task.checkCancellation()
      draft = DashboardSettingsDraft(settings)
      error = nil
      fieldErrors = [:]
      conflict = false
      saved = false
      numberText = [:]
      writeDenied = false
    } catch is CancellationError {} catch { self.error = error.localizedDescription }
  }
  private func save() async {
    guard let draft, draft.hasSavableChanges, canEdit, !conflict else { return }
    isSaving = true
    error = nil
    fieldErrors = [:]
    defer { isSaving = false }
    do {
      let result = try await model.saveDashboardSettings(dashboardID, patch: draft.patch)
      self.draft = draft.rebased(afterSaving: result)
      saved = true
      numberText = [:]
    } catch let validation as DashboardSettingsValidationError {
      error = validation.message
      fieldErrors = validation.fields
    } catch let problem as TesseraeClientError {
      error = problem.localizedDescription
      if case .forbidden = problem { writeDenied = true }
      if case .server(let code, _, _) = problem {
        conflict = ["revision_conflict", "schema_conflict"].contains(code)
      }
    } catch is CancellationError {} catch { self.error = error.localizedDescription }
  }
}

private struct DashboardIconPicker: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Binding var selection: String
  @ScaledMetric(relativeTo: .title2) private var iconSize: CGFloat = 30

  private struct Icon: Identifiable {
    let id: String
    let label: String
  }
  private static let icons: [Icon] = [
    .init(id: "", label: "Default"), .init(id: "house", label: "Home"),
    .init(id: "calendar", label: "Calendar"), .init(id: "sun", label: "Weather"),
    .init(id: "music-notes", label: "Music"), .init(id: "image", label: "Photos"),
    .init(id: "cooking-pot", label: "Food"), .init(id: "check-square", label: "Tasks"),
    .init(id: "chart-bar", label: "Statistics"),
  ]
  private var icons: [Icon] {
    Self.icons.contains { $0.id == selection }
      ? Self.icons : Self.icons + [.init(id: selection, label: "Current icon")]
  }

  static func label(for value: String) -> String {
    String(
      localized: String.LocalizationValue(icons.first { $0.id == value }?.label ?? "Current icon"))
  }

  var body: some View {
    ScrollView {
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 140 : 88))],
        spacing: 14
      ) {
        ForEach(icons) { icon in
          Button {
            selection = icon.id
            dismiss()
          } label: {
            VStack(spacing: 12) {
              PhosphorIcon(name: icon.id, size: iconSize)
              Text(LocalizedStringKey(icon.label)).font(.caption)
                .foregroundStyle(.primary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 86)
            .padding(12)
            .background(
              selection == icon.id
                ? TesseraeTheme.accentSoft : TesseraeTheme.surface,
              in: .rect(cornerRadius: 16)
            )
            .overlay(alignment: .topTrailing) {
              if selection == icon.id {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).padding(6)
              }
            }
          }
          .buttonStyle(.plain)
          .accessibilityLabel(LocalizedStringKey(icon.label))
          .accessibilityValue(
            selection == icon.id ? String(localized: "Selected") : String(localized: "Not selected")
          )
          .accessibilityIdentifier("dashboard-icon-\(icon.id.isEmpty ? "default" : icon.id)")
        }
      }
      .padding()
    }
    .tesseraeScreenBackground()
    .navigationTitle("Icon").navigationBarTitleDisplayMode(.inline)
  }
}
