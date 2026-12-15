import SwiftUI

/// Which app this build is: WiFi Connect, or TapIn (the same app with the layout from
/// UCCD3223 Lecture 3, User Interface Design). TapIn builds set APP_VARIANT=TAPIN.
enum AppVariant {
    static let isTapIn: Bool = {
        #if TAPIN
        return true
        #else
        return false
        #endif
    }()
}

/// TapIn's app: a tab bar that stays on every page (Lecture 3: fixed navigation), with
/// Home doing one job, the extras under Tools, numbers under Activity, and Settings.
struct TapInRootView: View {
    enum Tab: Hashable { case home, tools, activity, settings }

    @State private var tab: Tab = .home
    @State private var model = ConnectionModel()
    @State private var speedTest = SpeedTest()
    @State private var showWelcome = TapInRootView.firstLaunch
    @State private var accountsVersion = 0
    @Environment(\.scenePhase) private var scenePhase

    /// The welcome page shows once, on the first launch (Lecture 3: remove unnecessary steps).
    private static let welcomedKey = "tapInWelcomed"
    private static var firstLaunch: Bool {
        #if DEBUG
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "demoState") != nil { return defaults.string(forKey: "demoScreen") == "welcome" }
        if defaults.string(forKey: "testStudentID") != nil { return false }
        #endif
        return !UserDefaults.standard.bool(forKey: welcomedKey)
    }

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                TapInHomeView(model: model, speedTest: speedTest, openSettings: { tab = .settings })
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(Tab.home)
                TapInToolsView(speedTest: speedTest, openSettings: { tab = .settings })
                    .tabItem { Label("Tools", systemImage: "gauge.with.dots.needle.33percent") }
                    .tag(Tab.tools)
                NavigationStack { TapInActivityView() }
                    .tabItem { Label("Activity", systemImage: "chart.bar.fill") }
                    .tag(Tab.activity)
                SettingsView(inTab: true)
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(Tab.settings)
            }
            .accessibilityHidden(showWelcome)

            if showWelcome {
                WelcomeView {
                    UserDefaults.standard.set(true, forKey: Self.welcomedKey)
                    showWelcome = false
                    if !Credentials.isConfigured { tab = .settings }
                    Task { await Notifier.requestPermission() }
                }
                .accessibilityAddTraits(.isModal)
                .zIndex(1)
            }
        }
        .onAppear(perform: applyDemo)
        .onOpenURL { url in
            guard url.scheme == "wificonnect" else { return }
            showWelcome = false
            if url.host == "connect", Credentials.isConfigured {
                tab = .home
                Task { await model.connect() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .connectRequested)) { _ in
            ConnectRequest.pending = false
            tab = .home
            if Credentials.isConfigured, model.state != .working {
                Task { await model.connect(trigger: .widget) }
            }
        }
        .onChange(of: scenePhase, initial: true) {
            guard scenePhase == .active else { return }
            if ConnectRequest.pending {
                ConnectRequest.pending = false
                if Credentials.isConfigured { Task { await model.connect(trigger: .widget) } }
            } else {
                Task { await model.catchUp() }
            }
        }
    }

    /// Launch arguments for the README screenshots, e.g. `-demoState connected -demoScreen tools`.
    private func applyDemo() {
        #if DEBUG
        let defaults = UserDefaults.standard
        guard let demoState = defaults.string(forKey: "demoState") else { return }
        if let id = defaults.string(forKey: "demoStudentID") {
            Credentials.studentID = id
            Credentials.password = "password"
        }
        History.seedDemo()
        SpeedHistory.seedDemo()
        speedTest.showDemoResult()
        switch demoState {
        case "working":
            model.state = .working
            SignInProgress.shared.step = .signingIn
            SignInProgress.shared.portal = "203.0.144.1"
        case "connected": model.state = .connected(String(localized: "You're signed in and ready to go."))
        case "failed": model.state = .failed(LoginError.notOnWiFi(nil).localizedDescription)
        default: model.state = .idle
        }
        switch defaults.string(forKey: "demoScreen") {
        case "tools": tab = .tools
        case "activity": tab = .activity
        case "settings": tab = .settings
        default: break
        }
        #endif
    }
}

// MARK: - Home

/// Home does one job: show whether you're online and connect or disconnect, with the big
/// button at the bottom where the thumb rests (Lecture 3: purpose, buttons, thumb zone).
struct TapInHomeView: View {
    let model: ConnectionModel
    let speedTest: SpeedTest
    var openSettings: () -> Void

    @State private var task: Task<Void, Never>?
    @State private var studentID = Credentials.studentID
    @State private var otherAccounts = Accounts.others
    @State private var copied = false
    @AppStorage(SettingsKey.wifiName) private var wifiName = SettingsKey.defaultWifiName
    @AppStorage(AccentChoice.storageKey) private var accent: AccentChoice = .blue
    @Environment(\.colorScheme) private var colorScheme
    private var progress: SignInProgress { SignInProgress.shared }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                ScrollView {
                    VStack(spacing: 16) {
                        chips
                        statusCard(now: context.date)
                        if model.state == .working { stepsCard }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Campus Wi-Fi")
            .safeAreaInset(edge: .bottom) { bottomBar }
            .onAppear {
                studentID = Credentials.studentID
                otherAccounts = Accounts.others
            }
            .sensoryFeedback(trigger: model.state) { _, new in
                switch new {
                case .connected: return .success
                case .failed: return .error
                default: return nil
                }
            }
        }
    }

    // The network and student ID, with a quick switch when another account is saved.
    private var chips: some View {
        HStack(spacing: 8) {
            Chip(symbol: "wifi", text: wifiName.isEmpty ? String(localized: "Not Set") : wifiName)
                .accessibilityLabel(Text("Network") + Text(verbatim: " \(wifiName)"))
            if otherAccounts.isEmpty {
                Chip(symbol: "person.text.rectangle", text: studentID.isEmpty ? String(localized: "Not Set") : studentID)
                    .accessibilityLabel(Text("Student ID") + Text(verbatim: " \(studentID)"))
            } else {
                Menu {
                    Section("Switch Account") {
                        ForEach(otherAccounts) { account in
                            Button(account.studentID) {
                                Accounts.switchTo(account)
                                studentID = Credentials.studentID
                                otherAccounts = Accounts.others
                            }
                        }
                    }
                } label: {
                    Chip(symbol: "person.text.rectangle", text: studentID, showsMenu: true)
                }
                .accessibilityLabel(Text("Student ID") + Text(verbatim: " \(studentID)"))
                .accessibilityHint(Text("Switch Account"))
            }
            Spacer(minLength: 0)
        }
    }

    private func statusCard(now: Date) -> some View {
        let history = History.load()
        let since = history.first { $0.result == .signedIn }?.date
        let week = history.filter { $0.result == .signedIn && now.timeIntervalSince($0.date) < 7 * 24 * 3600 }.count
        return VStack(spacing: 0) {
            StatusDisc(state: model.state, step: progress.step, color: tint)
                .padding(.top, 6)
            Text(title)
                .font(.title.weight(.heavy))
                .tracking(-0.5)
                .multilineTextAlignment(.center)
                .padding(.top, 16)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(TapInColors.secondaryText(colorScheme))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            if case .connected = model.state {
                HStack(spacing: 0) {
                    Fact(value: since.map { Self.duration(now.timeIntervalSince($0)) } ?? "–", label: "Online For")
                    Fact(value: speedTest.download.map { "\(SpeedTest.format($0)) Mbps" } ?? "–", label: "Last Speed")
                    Fact(value: "\(week)", label: "This Week")
                }
                .padding(.top, 18)
            }
            if case .failed = model.state, !model.failedSigningOut {
                Button {
                    let saved = UserDefaults.standard.string(forKey: SettingsKey.lastPortalURL).flatMap(URL.init(string:))
                    UIApplication.shared.open(saved ?? URL(string: "http://captive.apple.com/")!)
                } label: {
                    Label("Open Login Page", systemImage: "safari")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .padding(.top, 14)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .animation(.default, value: model.state)
    }

    /// What's happening while signing in, step by step (Lecture 3: feedback within a second).
    private var stepsCard: some View {
        let current = progress.step ?? .finding
        return VStack(spacing: 0) {
            StepRow(state: rowState(.finding, current),
                    title: current > .finding ? String(localized: "Found the login page") : String(localized: "Finding the login page"),
                    detail: progress.portal ?? String(localized: "Asking the Wi-Fi where to sign in"))
            Divider().padding(.leading, 44)
            StepRow(state: rowState(.signingIn, current),
                    title: String(localized: "Signing in as \(studentID)"),
                    detail: String(localized: "Sending your student ID and password"))
            Divider().padding(.leading, 44)
            StepRow(state: rowState(.checking, current),
                    title: String(localized: "Checking the internet"),
                    detail: String(localized: "Then the button turns green"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .bottom)))
        .animation(.snappy, value: progress.step)
    }

    private func rowState(_ step: SignInProgress.Step, _ current: SignInProgress.Step) -> StepRow.Phase {
        step < current ? .done : (step == current ? .active : .waiting)
    }

    // The big button, in the easy thumb zone, and the IP address above it.
    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let ip = NetworkInfo.wifiIPAddress(), model.state != .working {
                Button {
                    UIPasteboard.general.string = ip
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Text(copied ? String(localized: "Copied") : String(localized: "IP \(ip) · tap to copy"))
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(TapInColors.secondaryText(colorScheme))
                        .contentTransition(.opacity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("IP Address") + Text(verbatim: " \(ip)"))
            }
            Button(action: mainAction) {
                Label(buttonTitle, systemImage: buttonSymbol)
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .foregroundStyle(buttonForeground)
                    .background(buttonBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(TapInPressStyle())
            .accessibilityLabel(buttonTitle)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func mainAction() {
        if !Credentials.isConfigured {
            openSettings()
            return
        }
        switch model.state {
        case .working:
            task?.cancel()
            task = nil
            model.state = .idle
        case .connected:
            task = Task { await model.signOut() }
        case .failed where model.failedSigningOut:
            task = Task { await model.signOut() }
        default:
            task = Task { await model.connect() }
        }
    }

    private var isConnected: Bool {
        if case .connected = model.state { return true }
        return false
    }

    private var tint: Color {
        switch model.state {
        case .connected: return .green
        case .failed: return .orange
        case .signedOut: return .gray
        default: return accent.color
        }
    }

    private var title: String {
        switch model.state {
        case .idle: return Credentials.isConfigured ? String(localized: "Ready") : String(localized: "Welcome")
        case .working: return String(localized: "Signing In…")
        case .connected: return String(localized: "Connected")
        case .failed: return model.failedSigningOut ? String(localized: "Couldn't Sign Out") : String(localized: "Couldn't Sign In")
        case .signedOut: return String(localized: "Signed Out")
        }
    }

    private var detail: String {
        switch model.state {
        case .idle:
            return Credentials.isConfigured
                ? String(localized: "Join your school's Wi-Fi, then tap Connect.")
                : String(localized: "Add your student ID and password to get started.")
        case .working:
            let number = (progress.step ?? .finding).rawValue
            return String(localized: "Step \(number) of 3")
        case .connected(let message), .failed(let message): return message
        case .signedOut: return String(localized: "You've signed out of the campus Wi-Fi.")
        }
    }

    private var buttonTitle: String {
        if !Credentials.isConfigured { return String(localized: "Add Student ID") }
        switch model.state {
        case .working: return String(localized: "Cancel")
        case .connected: return String(localized: "Disconnect")
        case .failed: return model.failedSigningOut ? String(localized: "Try Again") : String(localized: "Try Again")
        default: return String(localized: "Connect")
        }
    }

    private var buttonSymbol: String {
        if !Credentials.isConfigured { return "person.crop.circle.badge.plus" }
        switch model.state {
        case .working: return "xmark"
        case .connected: return "power"
        case .failed: return "arrow.clockwise"
        default: return "wifi"
        }
    }

    // Colours with at least 4.5:1 contrast for the button's words (Lecture 3: contrast ratio).
    private var buttonBackground: Color {
        switch model.state {
        case .working: return Color(.tertiarySystemFill)
        case .connected: return colorScheme == .dark ? Color(white: 0.92) : Color(white: 0.11)
        case .failed: return TapInColors.orange
        default: return TapInColors.strong(accent)
        }
    }

    private var buttonForeground: Color {
        switch model.state {
        case .working: return .primary
        case .connected: return colorScheme == .dark ? .black : .white
        default: return .white
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds) / 60)
        let hours = total / 60, minutes = total % 60
        return hours == 0 ? String(localized: "\(minutes) min") : String(localized: "\(hours) h \(minutes) min")
    }
}

/// Colours chosen for readable contrast on white and on dark backgrounds.
enum TapInColors {
    static let orange = Color(red: 0.76, green: 0.37, blue: 0.0)

    /// The main colour, darkened enough for white words on it.
    static func strong(_ accent: AccentChoice) -> Color {
        switch accent {
        case .blue: return Color(red: 0.0, green: 0.40, blue: 0.84)
        case .green: return Color(red: 0.12, green: 0.48, blue: 0.20)
        case .purple: return Color(red: 0.49, green: 0.23, blue: 0.70)
        case .orange: return orange
        case .pink: return Color(red: 0.78, green: 0.10, blue: 0.32)
        }
    }

    static func secondaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.78) : Color(white: 0.27)
    }
}

/// The big round status sign: a ring fills up step by step while signing in.
private struct StatusDisc: View {
    let state: ConnectionModel.State
    let step: SignInProgress.Step?
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.12)).frame(width: 150, height: 150)
            if state == .working {
                Circle()
                    .trim(from: 0, to: CGFloat(step?.rawValue ?? 1) / 3)
                    .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 142, height: 142)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: step)
            }
            Circle()
                .fill(color.gradient)
                .frame(width: 100, height: 100)
                .shadow(color: color.opacity(0.35), radius: 14, y: 8)
            Image(systemName: symbol)
                .font(.system(size: 42, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
        }
        .animation(.spring(duration: 0.45), value: state)
        .accessibilityHidden(true)
    }

    private var symbol: String {
        switch state {
        case .idle, .working: return "wifi"
        case .connected: return "checkmark"
        case .failed: return "wifi.exclamationmark"
        case .signedOut: return "wifi.slash"
        }
    }
}

private struct StepRow: View {
    enum Phase { case done, active, waiting }
    let state: Phase
    let title: String
    let detail: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                switch state {
                case .done:
                    Circle().fill(Color.green).frame(width: 28, height: 28)
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                case .active:
                    ProgressView().controlSize(.regular)
                case .waiting:
                    Circle().strokeBorder(Color(.systemGray3), lineWidth: 2).frame(width: 28, height: 28)
                }
            }
            .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(state == .waiting ? TapInColors.secondaryText(colorScheme) : .primary)
                Text(verbatim: detail)
                    .font(.footnote)
                    .foregroundStyle(TapInColors.secondaryText(colorScheme))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityValue(state == .done ? Text("Completed") : (state == .active ? Text("In Progress") : Text("")))
    }
}

private struct Chip: View {
    let symbol: String
    let text: String
    var showsMenu = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.caption.weight(.semibold))
            Text(verbatim: text).font(.subheadline.weight(.semibold)).lineLimit(1)
            if showsMenu { Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
        }
        .foregroundStyle(TapInColors.secondaryText(colorScheme))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
    }
}

private struct Fact: View {
    let value: String
    let label: LocalizedStringKey
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: value)
                .font(.headline.weight(.heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(TapInColors.secondaryText(colorScheme))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct TapInPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

// MARK: - Tools

/// The extras, moved off Home into one list that looks like every other list (Lecture 3:
/// limit choices on the main page; consistency).
struct TapInToolsView: View {
    let speedTest: SpeedTest
    var openSettings: () -> Void
    @State private var showHowTo = false
    @State private var showAutomation = false
    @State private var afterHowTo: HowToView.Destination?

    var body: some View {
        NavigationStack {
            List {
                Section("Check the Wi-Fi") {
                    NavigationLink {
                        SpeedTestView(test: speedTest, showsDone: false)
                    } label: {
                        ToolRow(symbol: "speedometer", color: .orange, title: "Speed Test",
                                detail: speedTest.summary.map { String(localized: "Last: \($0)") } ?? String(localized: "Ping, download and upload"))
                    }
                    NavigationLink {
                        ServiceCheckView(showsDone: false)
                    } label: {
                        ToolRow(symbol: "checklist", color: .blue, title: "Is It Just Me?",
                                detail: String(localized: "Check Google, Teams, the UTAR Portal…"))
                    }
                    NavigationLink {
                        SpeedHistoryView()
                    } label: {
                        ToolRow(symbol: "mappin.and.ellipse", color: .green, title: "Best Spots on Campus",
                                detail: bestSpot)
                    }
                }
                Section("Help") {
                    Button {
                        showHowTo = true
                    } label: {
                        ToolRow(symbol: "questionmark", color: .indigo, title: "How to Use",
                                detail: String(localized: "6 short steps"), showsChevron: true)
                    }
                    Button {
                        showAutomation = true
                    } label: {
                        ToolRow(symbol: "bolt.fill", color: .teal, title: "Sign In Faster",
                                detail: String(localized: "Shortcut and Remember me"), showsChevron: true)
                    }
                    NavigationLink {
                        ShareSetupView()
                    } label: {
                        ToolRow(symbol: "qrcode", color: .pink, title: "Share Setup",
                                detail: String(localized: "QR Code & Link"))
                    }
                }
            }
            .navigationTitle("Tools")
            .sheet(isPresented: $showHowTo, onDismiss: {
                switch afterHowTo {
                case .settings: openSettings()
                case .autoSignIn: showAutomation = true
                case nil: break
                }
                afterHowTo = nil
            }) {
                HowToView(hasCredentials: Credentials.isConfigured) { afterHowTo = $0 }
                    .presentationCornerRadius(36)
            }
            .sheet(isPresented: $showAutomation) {
                AutomationGuideView().presentationCornerRadius(36)
            }
        }
    }

    private var bestSpot: String {
        guard let best = SpeedHistory.bestSpots(SpeedHistory.load()).first else {
            return String(localized: "Name where you are after a speed test")
        }
        return String(localized: "\(best.place) is fastest, \(SpeedTest.format(best.download)) Mbps")
    }
}

private struct ToolRow: View {
    let symbol: String
    let color: Color
    let title: LocalizedStringKey
    let detail: String
    var showsChevron = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(verbatim: detail)
                    .font(.footnote)
                    .foregroundStyle(TapInColors.secondaryText(colorScheme))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Activity

/// Numbers and the sign-in history together.
struct TapInActivityView: View {
    var body: some View {
        StatsView(showsDone: false)
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        Label("Sign-In History", systemImage: "clock.arrow.circlepath")
                    }
                }
            }
    }
}
