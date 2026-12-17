import SwiftUI

struct SettingsView: View {

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette

    @State private var showResetConfirmation = false
    @State private var reminderRefused = false

    var body: some View {
        @Bindable var settings = settings

        Panel_Scaffold(title: settings.t("settings.title")) {
            SectionLabel(text: settings.t("settings.language"))
            GlowCard {
                NeonSegmented(
                    options: AppLanguage.allCases.map {
                        ($0, $0 == .pt ? "Português (PT)" : "English (EN)")
                    },
                    selection: $settings.language)
            }

            SectionLabel(text: settings.t("settings.appearance"))
            GlowCard {
                NeonSegmented(
                    options: AppTheme.allCases.map {
                        ($0, settings.t("settings.theme.\($0.rawValue)"))
                    },
                    selection: $settings.theme)
            }

            SectionLabel(text: settings.t("settings.audio"))
            GlowCard {
                VStack(spacing: 14) {
                    SettingRow(title: settings.t("settings.sound")) {
                        Toggle("", isOn: $settings.soundEnabled).labelsHidden()
                    }
                    SettingRow(title: settings.t("settings.music")) {
                        Toggle("", isOn: $settings.musicEnabled).labelsHidden()
                    }
                    #if os(iOS)
                    SettingRow(title: settings.t("settings.haptics")) {
                        Toggle("", isOn: $settings.hapticsEnabled).labelsHidden()
                    }
                    #endif
                }
            }

            SectionLabel(text: settings.t("settings.controls"))
            GlowCard {
                VStack(spacing: 14) {
                    SettingRow(title: settings.t("settings.autoPlunge"),
                               subtitle: settings.t("settings.autoPlunge.hint")) {
                        Toggle("", isOn: $settings.autoPlunge).labelsHidden()
                    }
                }
            }

            SectionLabel(text: settings.t("settings.game"))
            GlowCard {
                SettingRow(title: settings.t("settings.balls")) {
                    NeonSegmented(options: [(3, "3"), (5, "5")],
                                  selection: $settings.ballCount)
                        .frame(width: 120)
                }
            }

            SectionLabel(text: settings.t("puzzle.daily"))
            GlowCard {
                VStack(spacing: 14) {
                    SettingRow(title: settings.t("settings.reminder"),
                               subtitle: settings.t(reminderRefused ? "settings.reminder.refused"
                                                                    : "settings.reminder.hint")) {
                        Toggle("", isOn: reminder).labelsHidden()
                            .accessibilityLabel(Text(settings.t("settings.reminder")))
                    }
                    if settings.reminderEnabled {
                        SettingRow(title: settings.t("settings.reminder.time")) {
                            DatePicker("", selection: reminderTime, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                                .environment(\.locale, settings.locale)
                                .accessibilityLabel(Text(settings.t("settings.reminder.time")))
                        }
                    }
                }
            }

            SectionLabel(text: settings.t("settings.data"))
            GlowCard {
                Button {
                    showResetConfirmation = true
                } label: {
                    HStack {
                        Image(systemName: "trash")
                        Text(settings.t("settings.resetScores"))
                        Spacer()
                    }
                    .font(Typography.body(15))
                    .foregroundStyle(palette.dangerColor)
                }
                .buttonStyle(.plain)
            }

            footer
        }
        .task {
            if settings.reminderEnabled, await DailyReminder.isDenied() {
                settings.reminderEnabled = false
                reminderRefused = true
            }
        }
        .confirmationDialog(settings.t("settings.resetConfirm"),
                            isPresented: $showResetConfirmation,
                            titleVisibility: .visible) {
            Button(settings.t("settings.resetScores"), role: .destructive) {
                settings.clearRecords()
            }
            Button(settings.t("common.cancel"), role: .cancel) {}
        }
    }

    /// Only stays on if the system lets the app send notifications.
    private var reminder: Binding<Bool> {
        Binding(get: { settings.reminderEnabled }, set: { wanted in
            reminderRefused = false
            guard wanted else { settings.reminderEnabled = false; return }
            Task {
                let allowed = await DailyReminder.askPermission()
                settings.reminderEnabled = allowed
                reminderRefused = !allowed
            }
        })
    }

    private var reminderTime: Binding<Date> {
        let calendar = Calendar.current
        return Binding(get: {
            calendar.date(bySettingHour: settings.reminderMinutes / 60,
                          minute: settings.reminderMinutes % 60, second: 0, of: Date()) ?? Date()
        }, set: { date in
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            settings.reminderMinutes = (parts.hour ?? 19) * 60 + (parts.minute ?? 0)
        })
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Text(settings.t("about.developedBy"))
                .font(Typography.label(12))
                .foregroundStyle(palette.dimColor)
            Text("\(settings.t("about.version")) \(AppInfo.version)")
                .font(Typography.mono(11))
                .foregroundStyle(palette.faintColor)
        }
        .padding(.top, 16)
    }
}
