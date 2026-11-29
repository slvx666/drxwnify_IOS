import SwiftUI
import UserNotifications

/// Модель будильника (Android 2.3.0 AlarmSettings.kt).
struct MusicAlarm: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var hour: Int
    var minute: Int
    var days: [Int] = [] // 1 = Вс, 2 = Пн, ..., 7 = Сб
    var playlistId: String? = nil
    var playlistName: String? = nil
    var isEnabled: Bool = true

    var timeString: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var daysString: String {
        if days.isEmpty {
            return L("alarm_not_scheduled")
        }
        if days.count == 7 {
            return L("every_day")
        }
        let weekdayNames = ["", "Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
        return days.sorted().compactMap { d in (d >= 1 && d <= 7) ? weekdayNames[d] : nil }.joined(separator: ", ")
    }
}

final class MusicAlarmStore: ObservableObject {
    static let shared = MusicAlarmStore()
    private static let key = "drx.alarms"

    @Published var alarms: [MusicAlarm] = []

    init() {
        load()
    }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let list = try? JSONDecoder().decode([MusicAlarm].self, from: data) else {
            self.alarms = []
            return
        }
        self.alarms = list
    }

    func save() {
        if let data = try? JSONEncoder().encode(alarms) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
        scheduleAll()
    }

    func add(_ alarm: MusicAlarm) {
        alarms.append(alarm)
        save()
    }

    func remove(at offsets: IndexSet) {
        alarms.remove(atOffsets: offsets)
        save()
    }

    func toggle(_ alarm: MusicAlarm) {
        if let idx = alarms.firstIndex(where: { $0.id == alarm.id }) {
            alarms[idx].isEnabled.toggle()
            save()
        }
    }

    func scheduleAll() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            center.getPendingNotificationRequests { requests in
                let oldAlarmIds = requests.filter { $0.content.userInfo["alarmId"] != nil }.map { $0.identifier }
                center.removePendingNotificationRequests(withIdentifiers: oldAlarmIds)

                for alarm in self.alarms where alarm.isEnabled {
                let content = UNMutableNotificationContent()
                content.title = L("alarm")
                content.body = alarm.playlistName.map { "Плейлист: \($0)" } ?? "Пора просыпаться!"
                content.sound = UNNotificationSound.default
                content.userInfo = ["playlistId": alarm.playlistId ?? "", "alarmId": alarm.id.uuidString]

                if alarm.days.isEmpty {
                    var dateComponents = DateComponents()
                    dateComponents.hour = alarm.hour
                    dateComponents.minute = alarm.minute
                    let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)
                    let request = UNNotificationRequest(identifier: alarm.id.uuidString, content: content, trigger: trigger)
                    center.add(request)
                } else {
                    for day in alarm.days {
                        var dateComponents = DateComponents()
                        dateComponents.weekday = day
                        dateComponents.hour = alarm.hour
                        dateComponents.minute = alarm.minute
                        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
                        let request = UNNotificationRequest(identifier: "\(alarm.id.uuidString)_\(day)", content: content, trigger: trigger)
                        center.add(request)
                    }
                }
                }
            }
        }
    }
}

/// Экран настроек будильника (Android AlarmSettings.kt).
struct AlarmSettingsScreen: View {
    @ObservedObject private var store = MusicAlarmStore.shared
    @EnvironmentObject private var env: AppEnvironment
    @State private var showingAddSheet = false

    var body: some View {
        List { ThemedRows {
            if store.alarms.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "alarm")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text(L("alarm_empty"))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .listRowBackground(Color.clear)
            } else {
                ForEach(store.alarms) { alarm in
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(alarm.timeString)
                                .font(.title2.monospacedDigit().weight(.bold))
                                .foregroundColor(alarm.isEnabled ? .primary : .secondary)
                            Text(alarm.daysString + (alarm.playlistName.map { " · \($0)" } ?? ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { alarm.isEnabled },
                            set: { _ in store.toggle(alarm) }
                        ))
                        .labelsHidden()
                    }
                    .padding(.vertical, 4)
                }
                .onDelete(perform: store.remove)
            }
            Section(footer: Text(L("ios_alarm_limitations"))) { EmptyView() }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("alarm"))
        .navigationBarItems(trailing: Button(action: { showingAddSheet = true }) {
            Image(systemName: "plus").barHit()
        }
        .accessibilityLabel(L("alarm_add")))
        .sheet(isPresented: $showingAddSheet) {
            AddAlarmSheet { newAlarm in
                store.add(newAlarm)
            }
            .themedSheet()
        }
    }
}

struct AddAlarmSheet: View {
    var onAdd: (MusicAlarm) -> Void
    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var env: AppEnvironment
    @State private var selectedDate = Date()
    @State private var selectedDays: Set<Int> = []
    @State private var selectedPlaylist: LocalPlaylist? = nil

    private static let weekdays: [(id: Int, title: String)] = [
        (2, "Пн"), (3, "Вт"), (4, "Ср"), (5, "Чт"), (6, "Пт"), (7, "Сб"), (1, "Вс")
    ]

    var body: some View {
        NavigationView {
            Form { ThemedRows {
                Section {
                    DatePicker("", selection: $selectedDate, displayedComponents: .hourAndMinute)
                        .datePickerStyle(WheelDatePickerStyle())
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                Section(header: Text(L("repeat"))) {
                    HStack(spacing: 6) {
                        ForEach(Self.weekdays, id: \.id) { day in
                            let isPicked = selectedDays.contains(day.id)
                            Button(action: {
                                if isPicked { selectedDays.remove(day.id) } else { selectedDays.insert(day.id) }
                            }) {
                                Text(day.title)
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(isPicked ? Color.accentColor : Color.secondary.opacity(0.2))
                                    .foregroundColor(isPicked ? Color(.systemBackground) : .primary)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(header: Text(L("alarm_select_playlist"))) {
                    let playlists = env.library.playlists()
                    if playlists.isEmpty {
                        Text(L("no_playlists")).font(.caption).foregroundColor(.secondary)
                    } else {
                        ForEach(playlists) { p in
                            Button(action: {
                                selectedPlaylist = (selectedPlaylist?.id == p.id) ? nil : p
                            }) {
                                HStack {
                                    Text(p.name).foregroundColor(.primary)
                                    Spacer()
                                    if selectedPlaylist?.id == p.id {
                                        Image(systemName: "checkmark").foregroundColor(.accentColor)
                                    }
                                }
                            }
                        }
                    }
                }
            }}
            .themedList()
            .listStyle(InsetGroupedListStyle())
            .navigationTitle(L("alarm_add"))
            .navigationBarItems(
                leading: Button(L("cancel")) { presentationMode.wrappedValue.dismiss() },
                trailing: Button(L("add")) {
                    saveAlarm()
                }
            )
        }
    }

    private func saveAlarm() {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: selectedDate)
        let minute = calendar.component(.minute, from: selectedDate)
        let alarm = MusicAlarm(
            hour: hour,
            minute: minute,
            days: Array(selectedDays),
            playlistId: selectedPlaylist?.id,
            playlistName: selectedPlaylist?.name,
            isEnabled: true
        )
        onAdd(alarm)
        presentationMode.wrappedValue.dismiss()
    }
}
