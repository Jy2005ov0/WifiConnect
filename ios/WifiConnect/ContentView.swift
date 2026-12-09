import SwiftUI

struct ContentView: View {
    @State private var model = ConnectionModel()
    @State private var hasCredentials = Credentials.isConfigured
    @State private var studentID = Credentials.studentID
    @AppStorage(SettingsKey.wifiName) private var wifiName = SettingsKey.defaultWifiName
    @State private var showSettings = false
    @State private var showAutomationGuide = false
    @State private var showHowTo = false
    /// Where a How to Use step's button goes, once the guide has closed.
    @State private var afterHowTo: HowToView.Destination?
    @State private var showHistory = false
    @State private var showShare = false
    @State private var showServices = false
    @State private var showStats = false
    @State private var showDemoSpeedHistory = false
    @State private var otherAccounts = Accounts.others
    @AppStorage(AccentChoice.storageKey) private var accent: AccentChoice = .blue
    @State private var pendingSetup: SharedSetup?
    @State private var speedTest = SpeedTest()
    @State private var showSpeedTest = false
    @State private var showWelcome = ContentView.startsWithWelcome
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            main
                .scaleEffect(showWelcome && !reduceMotion ? 0.94 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.45), value: showWelcome)
                // Out of VoiceOver's reach while the welcome page covers it.
                .accessibilityHidden(showWelcome)
            if showWelcome {
                WelcomeView {
                    showWelcome = false
                    if hasCredentials {
                        askForNotifications()
                    } else {
                        showSettings = true
                    }
                }
                .accessibilityAddTraits(.isModal)
                .zIndex(1)
            }
        }
    }

    /// Asks once the screen is free, so the question doesn't cover the welcome page or Settings.
    private func askForNotifications() {
        Task { await Notifier.requestPermission() }
    }

    /// The welcome page shows each time the app opens, unless turned off in Settings › Welcome Page,
    /// and not in screenshots or tests unless asked for.
    private static var startsWithWelcome: Bool {
        #if DEBUG
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "demoState") != nil { return defaults.string(forKey: "demoScreen") == "welcome" }
        if defaults.string(forKey: "testStudentID") != nil { return false }
        #endif
        return UserDefaults.standard.object(forKey: SettingsKey.showWelcome) as? Bool ?? true
    }

    private var main: some View {
        NavigationStack {
            // Scrolls only when it doesn't fit: a small iPhone (SE), large text or a long translation.
            ScrollView {
                VStack(spacing: 12) {
                    statusCard
                    // Refreshed every 15 seconds: the online time and this week's sign-ins.
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        let history = History.load()
                        VStack(spacing: 12) {
                            stats(history: history, now: context.date)
                            tiles(history: history, now: context.date)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 16)
                // A phone-like width on iPad, centered, so the cards don't stretch across the screen.
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .animation(.default, value: isConnected)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Campus Wi-Fi")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showHowTo = true
                    } label: {
                        // A solid circle with a ? inside, so help is easy to spot.
                        Image(systemName: "questionmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(.tint))
                    }
                    .accessibilityLabel("Help")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    AppearanceMenu()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        openSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: {
                hasCredentials = Credentials.isConfigured
                studentID = Credentials.studentID
                otherAccounts = Accounts.others
                if hasCredentials { askForNotifications() }
            }) {
                SettingsView()
                    .presentationCornerRadius(36)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showHowTo, onDismiss: {
                // One sheet at a time: open what the step asked for once the guide has gone.
                switch afterHowTo {
                case .settings: openSettings()
                case .autoSignIn: showAutomationGuide = true
                case nil: break
                }
                afterHowTo = nil
            }) {
                HowToView(hasCredentials: hasCredentials) { afterHowTo = $0 }
                    .presentationCornerRadius(36)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showAutomationGuide) {
                AutomationGuideView()
                    .presentationCornerRadius(36)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showHistory) {
                NavigationStack { HistoryView() }
                    .presentationCornerRadius(36)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showSpeedTest) {
                NavigationStack { SpeedTestView(test: speedTest) }
                    .presentationCornerRadius(36)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showServices) {
                NavigationStack { ServiceCheckView() }
                    .presentationCornerRadius(36)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showDemoSpeedHistory) {
                NavigationStack { SpeedHistoryView() }
                    .presentationCornerRadius(36)
            }
            .sheet(isPresented: $showStats) {
                NavigationStack { StatsView() }
                    .presentationCornerRadius(36)
            }
            .sheet(isPresented: $showShare) {
                NavigationStack { ShareSetupView() }
                    .presentationCornerRadius(36)
                    .presentationBackground(.regularMaterial)
            }
            .alert(
                "Use a classmate's setup?",
                isPresented: Binding(get: { pendingSetup != nil }, set: { if !$0 { pendingSetup = nil } }),
                presenting: pendingSetup
            ) { setup in
                Button("Use Setup") {
                    setup.apply()
                    pendingSetup = nil
                }
                Button("Cancel", role: .cancel) { pendingSetup = nil }
            } message: { setup in
                let mode = setup.useCustomPortal ? String(localized: "set manually") : String(localized: "automatic")
                Text("Wi-Fi: \(setup.wifiName). Login page: \(mode). Your own student ID and password stay the same.")
            }
            .sensoryFeedback(trigger: model.state) { _, new in
                switch new {
                case .connected: return .success
                case .failed: return .error
                default: return nil
                }
            }
            .onAppear {
                #if DEBUG
                if applyDemo() { return }
                if UserDefaults.standard.string(forKey: "testStudentID") != nil {
                    // End-to-end test: sign in (or out) straight away with the test account.
                    hasCredentials = true
                    studentID = Credentials.studentID
                    if UserDefaults.standard.string(forKey: "testAction") == "signOut" {
                        Task { await model.signOut() }
                    } else {
                        Task { await model.connect() }
                    }
                    return
                }
                #endif
                if !showWelcome {
                    if hasCredentials { askForNotifications() } else { showSettings = true }
                }
            }
            .onOpenURL { url in
                guard url.scheme == "wificonnect" else { return }
                showWelcome = false
                if let setup = SharedSetup(url: url) {
                    // Close anything open, so the "Use a classmate's setup?" question can show.
                    showSettings = false
                    showAutomationGuide = false
                    showSpeedTest = false
                    showHistory = false
                    showShare = false
                    showServices = false
                    showStats = false
                    showHowTo = false
                    afterHowTo = nil
                    pendingSetup = setup
                    return
                }
                if !hasCredentials { showSettings = true }
                if url.host == "connect", hasCredentials {
                    Task { await model.connect() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .connectRequested)) { _ in
                // From the widget or the Control Center button, while the app is running.
                connectRequestedElsewhere()
            }
            .onChange(of: scenePhase, initial: true) {
                guard scenePhase == .active, !isDemo, !isTest else { return }
                // A widget or Control Center tap that launched the app before it was listening.
                // Otherwise opening the app just shows "Tap to Connect": it connects when you tap.
                if ConnectRequest.pending {
                    connectRequestedElsewhere()
                } else {
                    // Signed in by the Shortcuts automation or a widget while the app was away?
                    Task { await model.catchUp() }
                }
            }
        }
    }

    /// The status card: a soft wash of the state's color from the top, the big circle and what's happening.
    private var statusCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                InfoChip(symbol: "wifi", text: wifiName.isEmpty ? String(localized: "Not Set") : wifiName, label: "Network")
                let idChip = InfoChip(symbol: "person.text.rectangle",
                                      text: studentID.isEmpty ? String(localized: "Not Set") : studentID,
                                      label: "Student ID", showsMenu: !otherAccounts.isEmpty)
                if otherAccounts.isEmpty {
                    idChip
                } else {
                    // Another saved account is one tap away.
                    Menu {
                        Section("Switch Account") {
                            ForEach(otherAccounts) { account in
                                Button {
                                    switchAccount(to: account)
                                } label: {
                                    Label(account.studentID, systemImage: "person.crop.circle")
                                }
                            }
                        }
                    } label: {
                        idChip
                    }
                    .accessibilityHint(Text("Switch Account"))
                }
            }
            .padding(.bottom, 4)

            // The big circle is the button: Connect, or Disconnect once connected.
            Button(action: primaryAction) {
                StatusBadge(state: model.state)
            }
            .buttonStyle(PressableStyle())
            .disabled(model.state == .working)
            .accessibilityLabel(hint ?? title)

            Text(hint ?? " ")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(model.state.tint(accent.color))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(model.state.tint(accent.color).opacity(0.14), in: Capsule())
                .opacity(hint == nil ? 0 : 1)
                .contentTransition(.opacity)
                .animation(.default, value: hint)
                .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text(title)
                    // Big type a little heavier and tighter, like the page title.
                    .font(.title.weight(.heavy))
                    .tracking(-0.5)
                    .multilineTextAlignment(.center)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 12)
            .padding(.horizontal, 8)
            .animation(.default, value: model.state)

            if case .failed = model.state, !model.failedSigningOut {
                // When the app can't get onto the Wi-Fi, Safari often still can: open the login page
                // there, where iPhone's saved password fills it in.
                Button {
                    let saved = UserDefaults.standard.string(forKey: SettingsKey.lastPortalURL).flatMap(URL.init(string:))
                    UIApplication.shared.open(saved ?? URL(string: "http://captive.apple.com/")!)
                } label: {
                    Label("Open Login Page", systemImage: "safari")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .padding(.top, 12)
            }

            TimelineView(.periodic(from: .now, by: 15)) { _ in
                if let ip = NetworkInfo.wifiIPAddress() {
                    IPChip(ip: ip).padding(.top, 12)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Color(.secondarySystemGroupedBackground)
                LinearGradient(colors: [model.state.tint(accent.color).opacity(0.16), .clear], startPoint: .top, endPoint: .bottom)
            }
            .animation(.easeInOut(duration: 0.6), value: model.state)
        }
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    /// Three numbers at a glance.
    private func stats(history: [HistoryEntry], now: Date) -> some View {
        let since = isConnected ? history.first { $0.result == .signedIn || $0.result == .alreadyOnline }?.date : nil
        let week = history.filter { $0.result == .signedIn && now.timeIntervalSince($0.date) < 7 * 24 * 3600 }.count
        let signIns = history.filter { $0.result == .signedIn }.count
        return HStack(spacing: 10) {
            StatCard(symbol: "timer", color: .green,
                     value: since.map { Self.minutes(Int(max(0, now.timeIntervalSince($0)) / 60)) } ?? "–",
                     label: "Online For")
            StatCard(symbol: "calendar", color: .blue, value: "\(week)", label: "Sign-Ins This Week")
            // About half a minute each time you'd otherwise type your ID and password on the login page.
            StatCard(symbol: "hourglass", color: .orange, value: Self.minutes((signIns * 30 + 59) / 60), label: "Time Saved")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Everything else, one tap away.
    private func tiles(history: [HistoryEntry], now: Date) -> some View {
        let lastSignIn = history.first.map { entry in
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .short
            return formatter.localizedString(for: entry.date, relativeTo: max(now, entry.date))
        }
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                Tile(symbol: "speedometer", color: .orange, title: "Speed",
                     value: speedTest.summary ?? String(localized: "Test")) { showSpeedTest = true }
                Tile(symbol: "checklist", color: .blue, title: "Check Services",
                     value: String(localized: "Is It Just Me?")) { showServices = true }
            }
            GridRow {
                Tile(symbol: "bolt.fill", color: .green, title: "Auto Sign-In",
                     value: String(localized: "Set Up")) { showAutomationGuide = true }
                Tile(symbol: "chart.bar.fill", color: .pink, title: "Stats",
                     value: String(localized: "Charts & Numbers")) { showStats = true }
            }
            GridRow {
                Tile(symbol: "clock.arrow.circlepath", color: .indigo, title: "History",
                     value: lastSignIn ?? String(localized: "None Yet")) { showHistory = true }
                Tile(symbol: "qrcode", color: .teal, title: "Share Setup",
                     value: String(localized: "QR Code & Link")) { showShare = true }
            }
        }
    }

    /// "5 min" or "2 h 5 min".
    private static func minutes(_ total: Int) -> String {
        let hours = total / 60, minutes = total % 60
        return hours == 0 ? String(localized: "\(minutes) min") : String(localized: "\(hours) h \(minutes) min")
    }

    private func switchAccount(to account: SavedAccount) {
        Accounts.switchTo(account)
        studentID = Credentials.studentID
        hasCredentials = Credentials.isConfigured
        otherAccounts = Accounts.others
    }

    private func connectRequestedElsewhere() {
        ConnectRequest.pending = false
        showWelcome = false
        if !hasCredentials {
            showSettings = true
        } else if model.state != .working {
            Task { await model.connect(trigger: .widget) }
        }
    }

    /// Opens Settings, asking for Face ID first when the app lock is on.
    private func openSettings() {
        guard AppLock.isEnabled, hasCredentials else {
            showSettings = true
            return
        }
        Task {
            if await AppLock.authenticate(reason: String(localized: "Unlock to see your student ID and password.")) {
                showSettings = true
            }
        }
    }

    private var isTest: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "testStudentID") != nil
        #else
        return false
        #endif
    }

    private var isDemo: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "demoState") != nil
        #else
        return false
        #endif
    }

    #if DEBUG
    /// Launch arguments used to take the README screenshots, e.g. `-demoState connected -demoScreen settings`.
    private func applyDemo() -> Bool {
        let defaults = UserDefaults.standard
        guard let demoState = defaults.string(forKey: "demoState") else { return false }
        if let id = defaults.string(forKey: "demoStudentID") {
            Credentials.studentID = id
            Credentials.password = "password"
        }
        hasCredentials = Credentials.isConfigured
        studentID = Credentials.studentID
        if defaults.string(forKey: "demoSpeed") != nil { speedTest.showDemoResult() }
        // Sign-ins to fill the history and the main page's numbers in screenshots.
        History.seedDemo()
        if defaults.bool(forKey: "demoNotify") { Task { await Notifier.signedIn(delay: 5) } }
        switch demoState {
        case "working": model.state = .working
        case "connected": model.state = .connected(String(localized: "You're signed in and ready to go."))
        case "failed": model.state = .failed(LoginError.stillOffline.localizedDescription)
        default: model.state = .idle
        }
        switch defaults.string(forKey: "demoScreen") {
        case "settings": showSettings = true
        case "guide": showAutomationGuide = true
        case "howto": showHowTo = true
        case "history":
            showHistory = true
        case "share":
            showShare = true
        case "services":
            showServices = true
        case "stats":
            showStats = true
        case "speedHistory":
            SpeedHistory.seedDemo()
            showDemoSpeedHistory = true
        case "speed":
            speedTest.showDemoResult()
            showSpeedTest = true
        default: break
        }
        return true
    }
    #endif

    private var title: String {
        switch model.state {
        case .idle: return hasCredentials ? String(localized: "Ready") : String(localized: "Welcome")
        case .working: return String(localized: "Signing In…")
        case .connected: return String(localized: "Connected")
        case .failed: return model.failedSigningOut ? String(localized: "Couldn't Sign Out") : String(localized: "Couldn't Sign In")
        case .signedOut: return String(localized: "Signed Out")
        }
    }

    private var isConnected: Bool {
        if case .connected = model.state { return true }
        return false
    }

    private var subtitle: String {
        switch model.state {
        case .idle:
            return hasCredentials
                ? String(localized: "Join your school's Wi-Fi, then tap the circle.") : String(localized: "Add your student ID and password to get started.")
        case .working: return String(localized: "Talking to your school's login page.")
        case .connected(let message), .failed(let message): return message
        case .signedOut: return String(localized: "You've signed out of the campus Wi-Fi.")
        }
    }

    /// What tapping the circle does, shown under it.
    private var hint: String? {
        if !hasCredentials { return String(localized: "Add Student ID") }
        switch model.state {
        case .working: return nil
        case .connected: return String(localized: "Tap to Disconnect")
        case .failed: return String(localized: "Tap to Try Again")
        case .idle, .signedOut: return String(localized: "Tap to Connect")
        }
    }

    private func primaryAction() {
        if !hasCredentials {
            showSettings = true
        } else if isConnected || (model.failedSigningOut && model.state != .idle) {
            // Disconnect, or try disconnecting again after it failed.
            Task { await model.signOut() }
        } else {
            Task { await model.connect() }
        }
    }
}

private struct StatusBadge: View {
    let state: ConnectionModel.State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AccentChoice.storageKey) private var accent: AccentChoice = .blue

    var body: some View {
        ZStack {
            // The outer ring breathes in and out every 4 seconds. It follows the clock rather
            // than starting an animation, so it doesn't jump back to the start (and look like
            // it's connecting again) after the Notification Center or Control Center is pulled down.
            TimelineView(.animation(paused: reduceMotion)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) / 4
                Circle()
                    .fill(state.tint(accent.color).opacity(0.10))
                    .frame(width: 188, height: 188)
                    // Still with Reduce Motion: a slow loop like this bothers people sensitive to motion.
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.04 * cos(phase * 2 * .pi))
            }
            Circle()
                .fill(state.tint(accent.color).opacity(0.14))
                .frame(width: 148, height: 148)
            Circle()
                .fill(state.tint(accent.color).gradient)
                .overlay {
                    // A gentle highlight so the disc reads like glass.
                    Circle().fill(
                        LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center)
                    )
                }
                .frame(width: 108, height: 108)
                .shadow(color: state.tint(accent.color).opacity(0.45), radius: 18, y: 10)
            Image(systemName: state.symbol)
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.variableColor.iterative, isActive: state == .working)
        }
        .animation(.spring(duration: 0.5), value: state)
    }
}

/// Shrinks a little while pressed, like a physical button.
private struct PressableStyle: ButtonStyle {
    var scale = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(duration: 0.3), value: configuration.isPressed)
    }
}

/// A small rounded label with an icon, e.g. the Wi-Fi name.
private struct InfoChip: View {
    let symbol: String
    let text: String
    let label: LocalizedStringKey
    var showsMenu = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .accessibilityLabel(Text(label))
            Text(text)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
            if showsMenu {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }
}

/// The phone's address on the Wi-Fi; tap to copy it.
private struct IPChip: View {
    let ip: String
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = ip
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: "IP")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tint)
                Text(copied ? String(localized: "Copied") : ip)
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: Capsule())
            .animation(.default, value: copied)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
        .accessibilityLabel(Text("IP Address") + Text(verbatim: " \(ip)"))
    }
}

/// A number with what it means underneath.
private struct StatCard: View {
    let symbol: String
    let color: Color
    let value: String
    let label: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .padding(.bottom, 6)
            Text(value)
                .font(.title3.weight(.heavy))
                .tracking(-0.4)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A button with a colored icon, a name and a short value.
private struct Tile: View {
    let symbol: String
    let color: Color
    let title: LocalizedStringKey
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(color.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.bottom, 8)
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.96))
    }
}

private extension ConnectionModel.State {
    var symbol: String {
        switch self {
        case .idle, .working: return "wifi"
        case .connected: return "checkmark"
        case .failed: return "wifi.exclamationmark"
        case .signedOut: return "wifi.slash"
        }
    }

    func tint(_ accent: Color) -> Color {
        switch self {
        case .idle, .working: return accent
        case .connected: return .green
        case .failed: return .orange
        case .signedOut: return .gray
        }
    }
}

#Preview {
    ContentView()
}
