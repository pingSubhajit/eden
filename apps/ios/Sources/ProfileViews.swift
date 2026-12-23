import EdenCore
import SwiftUI

/// Solid surfaces use the same neutral tones as the browser's sidebar.
enum Paper {
    static let page = Palette.ground
    static let ink = Palette.ink
    static let quiet = ink.opacity(0.66)
    static let rule = ink.opacity(0.15)
}

extension View {
    func paperPanel() -> some View {
        foregroundStyle(Paper.ink)
            .tint(Paper.ink)
            .background(Paper.page)
            .presentationBackground(Paper.page)
            .presentationDragIndicator(.hidden)
    }
}

struct PaperHeading<Actions: View>: View {
    let title: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            actions
        }
        .buttonStyle(.plain)
        .padding(.leading, 24)
        .padding(.trailing, 14)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }
}

struct PaperClose: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.body.weight(.medium))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Close")
        .accessibilityIdentifier("panel-close")
    }
}

struct PaperAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold))
            .foregroundStyle(Paper.page)
            .padding(.horizontal, 18)
            .frame(minHeight: 38)
            .background(Paper.ink, in: Capsule())
            .frame(minHeight: 44)
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.36)
    }
}

/// A profile always wears a letter. Symbols and colour belong to spaces.
struct ProfileMark: View {
    let name: String
    var size: CGFloat = 32

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.45, weight: .semibold))
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .foregroundStyle(Paper.ink)
            .background(Palette.selection, in: Circle())
            .accessibilityHidden(true)
    }
}

struct ProfileButton: View {
    let profiles: Profiles
    var sidebar = false
    @State private var showing = false

    var body: some View {
        let current = profiles.current.profile
        Button {
            Feel.tick.play()
            showing = true
        } label: {
            ProfileMark(name: current.name, size: sidebar ? 23 : 32)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Profile: \(current.name)")
        .accessibilityIdentifier("profile-switcher")
        .popover(isPresented: $showing) {
            ProfilesSheet(profiles: profiles, compact: sidebar)
        }
    }
}

struct ProfilesSheet: View {
    @Bindable var profiles: Profiles
    var compact = false
    @Environment(\.dismiss) private var dismiss
    @State private var making = false
    @State private var editing: Profile?

    var body: some View {
        VStack(spacing: 0) {
            if compact {
                HStack {
                    Text("Profiles").font(.footnote.weight(.semibold))
                    Spacer()
                }
                .frame(minHeight: 36)
                .padding(.horizontal, 14).padding(.top, 4)
                Divider().padding(.horizontal, 14)
            } else {
                PaperHeading(title: "Profiles") { PaperClose() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(profiles.list) { profile in
                        row(profile)
                        if !compact { Divider().overlay(Paper.rule).padding(.leading, 56) }
                    }
                    Button { making = true } label: {
                        HStack(spacing: compact ? 8 : 14) {
                            Image(systemName: "plus").frame(width: compact ? 24 : 42)
                            Text("New Profile").font(compact ? .footnote.weight(.medium) : .body.weight(.medium))
                        }
                        .frame(maxWidth: .infinity, minHeight: compact ? 38 : 60, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("profile-new")
                    if !compact {
                        Text("Each profile has its own spaces, sign-ins, history and bookmarks on this device. Settings and downloads are shared.")
                            .font(.footnote).foregroundStyle(Paper.quiet).lineSpacing(2)
                            .padding(.top, 12)
                    }
                }
                .padding(.horizontal, compact ? 14 : 24)
                .padding(.bottom, compact ? 6 : 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .buttonStyle(.plain)
        .frame(idealWidth: compact ? 250 : 370,
               idealHeight: compact ? min(460, 88 + CGFloat(profiles.list.count) * 48) : min(540, 250 + CGFloat(profiles.list.count) * 70))
        .paperPanel()
        .presentationDetents([.height(min(460, 254 + CGFloat(profiles.list.count) * 70)), .large])
        .sheet(isPresented: $making) { ProfileForm(profiles: profiles, editing: nil) }
        .sheet(item: $editing) { profile in ProfileForm(profiles: profiles, editing: profile) }
        .alert("Profiles", isPresented: Binding(
            get: { profiles.error != nil }, set: { if !$0 { profiles.error = nil } }
        )) { Button("OK") {} } message: { Text(profiles.error ?? "") }
    }

    private func row(_ profile: Profile) -> some View {
        let selected = profiles.current.profile.id == profile.id
        let spaces = profiles.browser(profile.id)?.spaces ?? []
        return HStack(spacing: 0) {
            Button {
                if selected { dismiss() }
                else {
                    Feel.tick.play()
                    profiles.open(profile.id)
                }
            } label: {
                HStack(spacing: compact ? 8 : 14) {
                    ProfileMark(name: profile.name, size: compact ? 24 : 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.name).font((compact ? Font.footnote : .body).weight(selected ? .semibold : .regular)).lineLimit(compact ? 1 : nil)
                        Text(spaces.count == 1 && spaces.first?.name == profile.name
                             ? "1 space" : spaces.map(\.name).joined(separator: ", "))
                            .font(compact ? .caption2 : .footnote).foregroundStyle(Paper.quiet).lineLimit(compact ? 1 : 2)
                    }
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").font(compact ? .caption.bold() : .subheadline.bold()).accessibilityHidden(true) }
                }
                .padding(.vertical, compact ? 4 : 12)
                .frame(minHeight: compact ? 48 : 68)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(profile.name)
            .accessibilityValue(spaces.map(\.name).joined(separator: ", "))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("profile-option-\(profile.id)")
            Button { editing = profile } label: {
                Image(systemName: "pencil").foregroundStyle(Paper.quiet)
                    .frame(width: compact ? 34 : 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Edit \(profile.name)")
            .accessibilityIdentifier("profile-edit-\(profile.id)")
        }
    }
}

private struct ProfileForm: View {
    let profiles: Profiles
    let editing: Profile?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var deleting = false
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            PaperHeading(title: editing == nil ? "New Profile" : "Edit Profile") {
                Button(editing == nil ? "Create" : "Save", action: save)
                    .buttonStyle(PaperAction()).disabled(trimmed.isEmpty)
                    .accessibilityIdentifier("profile-save")
                PaperClose()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 16) {
                        ProfileMark(name: trimmed.isEmpty ? "?" : trimmed, size: 54)
                        TextField("Profile name", text: $name, prompt: Text("Profile name").foregroundStyle(Paper.quiet))
                            .textFieldStyle(.plain).font(.title3.weight(.medium))
                            .focused($focused).submitLabel(.done).onSubmit(save)
                            .accessibilityIdentifier("profile-name")
                    }
                    Divider()
                    if editing == nil {
                        Text("Eden will open a new space with this name, signed out of all sites.")
                            .font(.subheadline).foregroundStyle(Paper.quiet)
                    }
                    if let editing, !editing.isPersonal {
                        Button("Delete Profile…", role: .destructive) {
                            focused = false
                            deleting = true
                        }
                        .buttonStyle(.plain).foregroundStyle(.red)
                    }
                }
                .padding(24)
            }
        }
        .onAppear { name = editing?.name ?? ""; focused = true }
        .paperPanel()
        .presentationDetents([.medium, .large])
        .confirmationDialog("Delete “\(editing?.name ?? "")”?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete Profile", role: .destructive) {
                if let editing { profiles.delete(editing.id) }
                dismiss()
            }
        } message: {
            Text("This removes its spaces, tabs, pins, bookmarks, history and website data from this device.")
        }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        if let editing { profiles.rename(editing.id, to: trimmed) }
        else { profiles.add(trimmed) }
        dismiss()
    }
}
