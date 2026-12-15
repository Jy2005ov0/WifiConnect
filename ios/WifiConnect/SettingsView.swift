import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    /// True as TapIn's Settings tab: no Done button, and changes are saved as you go.
    var inTab = false

    @State private var studentID = Credentials.studentID
    @State private var password = Credentials.password
    @State private var showPassword = false
    @State private var detecting = false
    @State private var detectMessage: String?
    @State private var language = AppLanguage.current
    @State private var showLanguageNotice = false
    @State private var otherAccounts = Accounts.others
    /// The password when Settings opened, to notice a change for the password reminder.
    @State private var originalPassword = Credentials.password
    @AppStorage(SettingsKey.alertWhenLoggedOut) private var alertWhenLoggedOut = true
    @AppStorage(SettingsKey.passwordReminderDays) private var reminderDays = 0

    @AppStorage(SettingsKey.wifiName) private var wifiName = SettingsKey.defaultWifiName
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .system
    @AppStorage(AccentChoice.storageKey) private var accent: AccentChoice = .blue
    @AppStorage(SettingsKey.showWelcome) private var showWelcome = true
    @AppStorage(SettingsKey.staySignedIn) private var staySignedIn = true
    @AppStorage(SettingsKey.notifyOnConnect) private var notifyOnConnect = true
    @AppStorage(SettingsKey.requireUnlock) private var requireUnlock = false
    @AppStorage(SettingsKey.useCustomPortal) private var useCustomPortal = false
    @AppStorage(SettingsKey.loginURL) private var loginURL = ""
    @AppStorage(SettingsKey.method) private var method = "POST"
    @AppStorage(SettingsKey.usernameField) private var usernameField = "username"
    @AppStorage(SettingsKey.passwordField) private var passwordField = "password"
    @AppStorage(SettingsKey.extraFields) private var extraFields = ""
    @AppStorage(SettingsKey.signOutURL) private var signOutURL = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // Named for VoiceOver, which otherwise only reads the placeholder until you type.
                    TextField("Student ID", text: $studentID)
                        .accessibilityLabel("Student ID")
                        // TapIn: digits first, as UTAR student IDs are numbers (letters still one tap away).
                        .keyboardType(AppVariant.isTapIn ? .numbersAndPunctuation : .default)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    HStack {
                        Group {
                            if showPassword {
                                TextField("Password", text: $password)
                            } else {
                                SecureField("Password", text: $password)
                            }
                        }
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Password")

                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showPassword ? String(localized: "Hide password") : String(localized: "Show password"))
                    }

                    ForEach(otherAccounts) { account in
                        Button {
                            switchAccount(to: account)
                        } label: {
                            HStack {
                                Label(account.studentID, systemImage: "person.crop.circle")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("Switch")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { Accounts.remove(otherAccounts[index]) }
                        otherAccounts = Accounts.others
                    }

                    Button {
                        addAnotherAccount()
                    } label: {
                        Label("Add Another Account", systemImage: "person.badge.plus")
                    }
                    .disabled(studentID.isEmpty || password.isEmpty)
                } header: {
                    Text("Account")
                } footer: {
                    Text("Saved in your iPhone's Keychain and only sent to your school's login page. Add another account to switch between them; swipe left on one to remove it.")
                }

                Section {
                    Picker("Remind Me to Change It", selection: $reminderDays) {
                        Text("Never").tag(0)
                        Text("Every 3 Months").tag(90)
                        Text("Every 6 Months").tag(180)
                    }
                    .onChange(of: reminderDays) {
                        Task { await Notifier.requestPermission() }
                        PasswordReminder.schedule()
                    }
                } header: {
                    Text("Password Reminder")
                } footer: {
                    Text("If your school asks you to change your password regularly, get a reminder, and a nudge to update it here too.")
                }

                Section {
                    TextField("Network Name", text: $wifiName)
                        .accessibilityLabel("Network Name")
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("School Wi-Fi")
                } footer: {
                    Text("The Wi-Fi name you join on campus. Used in the auto-connect guide.")
                }

                Section {
                    Toggle("Stay Signed In", isOn: $staySignedIn)
                        .onChange(of: staySignedIn) { KeepAlive.schedule() }
                    Toggle("Notify When Connected", isOn: $notifyOnConnect)
                } header: {
                    Text("Automatic Sign-In")
                } footer: {
                    Text("Stay Signed In checks in the background and signs you back in if the campus Wi-Fi logs you out. iOS decides exactly when it runs. Notifications appear when the app signs you in on its own.")
                }

                Section {
                    Toggle("Alert When Logged Out", isOn: $alertWhenLoggedOut)
                        .onChange(of: alertWhenLoggedOut) { KeepAlive.schedule() }
                } header: {
                    Text("Alerts")
                } footer: {
                    Text("Tells you when the campus Wi-Fi signs you out and the app couldn't sign you back in.")
                }

                Section {
                    Toggle(isOn: Binding(
                        get: { requireUnlock },
                        set: { newValue in
                            // Turning the lock on or off needs the same unlock.
                            Task {
                                if await AppLock.authenticate(reason: String(localized: "Confirm it's you to change the app lock.")) {
                                    requireUnlock = newValue
                                }
                            }
                        }
                    )) {
                        Text("Require \(AppLock.methodName)")
                    }
                } header: {
                    Text("Security")
                } footer: {
                    Text("Asks for \(AppLock.methodName) before showing Settings, where your password is saved.")
                }

                Section {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        Label("Sign-In History", systemImage: "clock.arrow.circlepath")
                    }
                    NavigationLink {
                        ShareSetupView()
                    } label: {
                        Label("Share Setup with Friends", systemImage: "qrcode")
                    }
                } header: {
                    Text("Help")
                }

                Section {
                    AppearancePicker(selection: $appearance)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    AccentPicker(selection: $accent)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 0))
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("The app's main colour: buttons, the Ready circle and charts.")
                }

                Section {
                    Toggle("Show When Opening the App", isOn: $showWelcome)
                        // Section headers aren't read with each row, so say what it shows.
                        .accessibilityLabel("Show Welcome Page When Opening the App")
                } header: {
                    Text("Welcome Page")
                } footer: {
                    Text("The page with the clock that you swipe up. Turn it off to go straight to the Wi-Fi circle.")
                }

                Section {
                    Picker("Language", selection: $language) {
                        Text("Same as Phone").tag(AppLanguage.system)
                        ForEach(AppLanguage.allCases.filter { $0 != .system }) { option in
                            Text(verbatim: option.nativeName).tag(option)
                        }
                    }
                    .onChange(of: language) {
                        language.apply()
                        showLanguageNotice = true
                    }
                }
                .alert("Close and reopen WiFi Connect to use the new language.", isPresented: $showLanguageNotice) {
                    Button("OK") {}
                }

                Section {
                    Toggle("Set Login Page Manually", isOn: $useCustomPortal.animation())

                    if useCustomPortal {
                        LabeledField("URL or Path", text: $loginURL, placeholder: "/login")
                            .keyboardType(.URL)
                        Picker("Method", selection: $method) {
                            Text("POST").tag("POST")
                            Text("GET").tag("GET")
                        }
                        LabeledField("ID Field", text: $usernameField, placeholder: "username")
                        LabeledField("Password Field", text: $passwordField, placeholder: "password")
                        TextField("Extra fields, one name=value per line", text: $extraFields, axis: .vertical)
                            .lineLimit(2...5)
                            .font(.callout.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    LabeledField("Sign-Out URL", text: $signOutURL, placeholder: "/logout")

                    Button {
                        Task { await detect() }
                    } label: {
                        HStack {
                            Text("Detect Login Page")
                            Spacer()
                            if detecting { ProgressView() }
                        }
                    }
                    .disabled(detecting)
                } header: {
                    Text("Login Page")
                } footer: {
                    if let detectMessage {
                        Text(verbatim: detectMessage)
                    } else {
                        Text("The login page is found automatically, even when each building uses a different address. If that doesn't work, join the school Wi-Fi and tap Detect Login Page, or fill it in manually. Enter just the path, like /login, so it works in every building.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !inTab {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { saveAndClose() }
                            .fontWeight(.semibold)
                    }
                }
            }
            .onChange(of: studentID) {
                Credentials.studentID = studentID.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .onChange(of: password) {
                Credentials.password = password
            }
            // Also when the sheet is swiped down.
            .onDisappear(perform: saveAccount)
        }
    }

    /// Saves what's in the boxes, so nothing typed is lost however Settings closes.
    private func saveAccount() {
        Credentials.studentID = studentID.trimmingCharacters(in: .whitespacesAndNewlines)
        Credentials.password = password
        if !password.isEmpty, password != originalPassword {
            originalPassword = password
            PasswordReminder.passwordChanged()
        }
    }

    private func switchAccount(to account: SavedAccount) {
        saveAccount()
        Accounts.switchTo(account)
        studentID = Credentials.studentID
        password = Credentials.password
        originalPassword = password
        otherAccounts = Accounts.others
    }

    /// Keeps the account in use in the list and empties the boxes for the next one.
    private func addAnotherAccount() {
        saveAccount()
        Accounts.keepCurrentAndStartNew()
        studentID = ""
        password = ""
        originalPassword = ""
        otherAccounts = Accounts.others
    }

    private func saveAndClose() {
        // Finish typing first, so the last character reaches the box's value, then save it.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        DispatchQueue.main.async {
            saveAccount()
            dismiss()
        }
    }

    private func detect() async {
        detecting = true
        defer { detecting = false }
        do {
            guard let form = try await PortalLogin().detectForm() else {
                detectMessage = String(localized: "You're already online, so there's no login page to detect. Try again right after joining the school Wi-Fi.")
                return
            }
            // Save a path rather than this building's address, so it also works in other blocks.
            if form.action.host == form.pageURL.host {
                var path = form.action.path.isEmpty ? "/" : form.action.path
                if let query = form.action.query { path += "?" + query }
                loginURL = path
            } else {
                loginURL = form.action.absoluteString
            }
            method = form.method
            usernameField = form.usernameField ?? usernameField
            passwordField = form.passwordField ?? passwordField
            let host = form.action.host ?? String(localized: "your school")
            detectMessage = useCustomPortal
                ? String(localized: "Found the login page at \(host). The details above have been updated.")
                : String(localized: "Found the login page at \(host). Automatic sign-in works here and in other buildings, so there's nothing to set up.")
        } catch {
            detectMessage = error.localizedDescription
        }
    }
}

private struct LabeledField: View {
    let label: LocalizedStringKey
    @Binding var text: String
    let placeholder: String

    init(_ label: LocalizedStringKey, text: Binding<String>, placeholder: String) {
        self.label = label
        self._text = text
        self.placeholder = placeholder
    }

    var body: some View {
        LabeledContent(label) {
            TextField(placeholder, text: $text)
                .accessibilityLabel(label)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }
}

#Preview {
    SettingsView()
}
