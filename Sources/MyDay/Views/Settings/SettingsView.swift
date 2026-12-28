import Foundation
import ServiceManagement
import SwiftUI

@MainActor
public final class SettingsViewModel: ObservableObject {
    @Published public var engineMode: EngineMode = .native
    @Published public var endpoint: String = ""
    @Published public var selectedModel: String = ""
    @Published public var analysisMode: AnalysisMode = .textFirst
    @Published public var captureInterval: Double = 20.0
    @Published public var batchDuration: Int = 10
    @Published public var idleTimeout: Double = 120.0
    @Published public var diffThreshold: Double = 2.5
    @Published public var retentionDays: Int = 7
    @Published public var maxStorageGB: Double = 5.0
    @Published public var cleanupPolicy: StorageCleanupPolicy = .bySize
    @Published public var currentStorageSize: String = ""
    @Published public var autoAnalyze: Bool = true
    @Published public var excludePrivateBrowsing: Bool = true
    @Published public var connectionStatus: String? = nil

    @Published fileprivate var loginItemStatus = SMAppService.mainApp.status
    @Published fileprivate var loginItemError: String?

    public init() {}

    fileprivate func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        defer { loginItemStatus = service.status }
        loginItemError = nil

        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            loginItemError = "Не удалось изменить запуск при входе: \(error.localizedDescription)"
        }
    }

    public func load(from settings: UserSettings) {
        self.engineMode = settings.engineMode
        self.endpoint = settings.lmStudioEndpoint
        self.selectedModel = settings.selectedModel
        self.analysisMode = settings.analysisMode
        self.captureInterval = settings.captureIntervalSeconds
        self.batchDuration = settings.batchDurationMinutes
        self.idleTimeout = settings.idleTimeoutSeconds
        self.diffThreshold = settings.diffThresholdPercent
        self.retentionDays = settings.retentionDays
        self.maxStorageGB = settings.maxStorageGB
        self.cleanupPolicy = settings.cleanupPolicy
        self.refreshStorageSize()
        self.autoAnalyze = settings.autoAnalyze
        self.excludePrivateBrowsing = settings.excludePrivateBrowsing
    }

    public func testConnection(appState: AppState) {
        connectionStatus = "Проверка..."
        Task {
            do {
                let models = try await LMStudioClient.shared.fetchAvailableModels(baseURL: endpoint)
                appState.availableModels = models
                appState.isLMStudioConnected = true
                self.connectionStatus = "OK! Найдено моделей: \(models.count)"
                if !models.contains(selectedModel), let first = models.first {
                    self.selectedModel = first
                }
            } catch {
                self.connectionStatus = "Ошибка подключения: \(error.localizedDescription)"
                appState.isLMStudioConnected = false
            }
        }
    }

    public func save(to appState: AppState) {
        var updated = appState.settings
        updated.engineMode = engineMode
        updated.lmStudioEndpoint = endpoint
        updated.selectedModel = selectedModel
        updated.analysisMode = analysisMode
        updated.captureIntervalSeconds = captureInterval
        updated.batchDurationMinutes = batchDuration
        updated.idleTimeoutSeconds = idleTimeout
        updated.diffThresholdPercent = diffThreshold
        updated.retentionDays = retentionDays
        updated.maxStorageGB = maxStorageGB
        updated.cleanupPolicy = cleanupPolicy
        updated.autoAnalyze = autoAnalyze
        updated.excludePrivateBrowsing = excludePrivateBrowsing

        appState.updateSettings(updated)
        refreshStorageSize()
    }

    public func refreshStorageSize() {
        self.currentStorageSize = TimelapseStorage.shared.calculateFormattedFramesSize()
    }

    public func runCleanupNow(appState: AppState) {
        TimelapseStorage.shared.runCleanup(
            policy: cleanupPolicy,
            retentionDays: retentionDays,
            maxStorageGB: maxStorageGB
        )
        refreshStorageSize()
        appState.showToast("Очистка хранилища выполнена")
    }
}

public struct SettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var vm: SettingsViewModel
    @Environment(\.dismiss) private var dismiss

    public init(appState: AppState, vm: SettingsViewModel = SettingsViewModel()) {
        self.appState = appState
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Настройки MyDay")
                    .font(.headline)
                Spacer()
                Button("Готово") {
                    vm.save(to: appState)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
            .background(Color(NSColor.windowBackgroundColor))
            .overlay(Divider(), alignment: .bottom)

            Form {
                Section("Общие") {
                    Toggle("Запускать MyDay при входе", isOn: Binding(
                        get: { vm.loginItemStatus == .enabled || vm.loginItemStatus == .requiresApproval },
                        set: { vm.setLaunchAtLogin($0) }
                    ))

                    if vm.loginItemStatus == .requiresApproval {
                        Text("Подтвердите запуск MyDay при входе в настройках macOS.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Открыть настройки macOS") {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }

                    if let loginItemError = vm.loginItemError {
                        Text(loginItemError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .onAppear { vm.loginItemStatus = SMAppService.mainApp.status }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    vm.loginItemStatus = SMAppService.mainApp.status
                }

                // Section 1: Режим движка анализа
                Section {
                    Picker("Режим работы:", selection: $vm.engineMode) {
                        Text(EngineMode.native.displayName).tag(EngineMode.native)
                        Text(EngineMode.lmStudio.displayName).tag(EngineMode.lmStudio)
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 8) {
                        Image(systemName: vm.engineMode == .native ? "bolt.fill" : "cpu")
                            .foregroundColor(vm.engineMode == .native ? .blue : .purple)
                        Text(vm.engineMode.localizedDescription)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)

                    if vm.engineMode == .lmStudio {
                        TextField("Endpoint LM Studio:", text: $vm.endpoint)
                            .textFieldStyle(.roundedBorder)

                        HStack {
                            Button("Проверить соединение") {
                                vm.testConnection(appState: appState)
                            }
                            if let status = vm.connectionStatus {
                                Text(status)
                                    .font(.caption)
                                    .foregroundColor(status.contains("OK") ? .green : .red)
                            }
                        }

                        if !appState.availableModels.isEmpty {
                            Picker("Модель:", selection: $vm.selectedModel) {
                                ForEach(appState.availableModels, id: \.self) { model in
                                    Text(model).tag(model)
                                }
                            }
                        }

                        Picker("Режим анализа:", selection: $vm.analysisMode) {
                            ForEach(AnalysisMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }

                        Text(vm.analysisMode.localizedDescription)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Toggle("Автоматический анализ при закрытии блока", isOn: $vm.autoAnalyze)
                    }
                } header: {
                    Text("Движок анализа и описания активности")
                }

                // Section 2: Оптимизация захвата
                Section {
                    HStack {
                        Text("Интервал снимков:")
                        Spacer()
                        Text("\(Int(vm.captureInterval)) сек")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $vm.captureInterval, in: 10...60, step: 5)

                    HStack {
                        Text("Длительность блока:")
                        Spacer()
                        Text("\(vm.batchDuration) мин")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: Binding(
                        get: { Double(vm.batchDuration) },
                        set: { vm.batchDuration = Int($0) }
                    ), in: 5...30, step: 5)

                    HStack {
                        Text("Таймаут неактивности:")
                        Spacer()
                        Text("\(Int(vm.idleTimeout)) сек")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $vm.idleTimeout, in: 60...300, step: 30)

                    HStack {
                        Text("Порог изменения экрана:")
                        Spacer()
                        Text("\(String(format: "%.1f", vm.diffThreshold))%")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $vm.diffThreshold, in: 1.0...10.0, step: 0.5)
                } header: {
                    Text("Интервалы и аппаратная оптимизация")
                }

                // Section 3: Конфиденциальность
                Section {
                    Toggle("Исключать приватные окна браузеров", isOn: $vm.excludePrivateBrowsing)
                    Text("Окна в режиме Инкогнито и Частного доступа (Zen, Safari, Chrome, Arc, Brave, Firefox и др.) автоматически не записываются.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                } header: {
                    Text("Конфиденциальность")
                }

                // Section 4: Хранилище
                Section {
                    Picker("Способ автоочистки:", selection: $vm.cleanupPolicy) {
                        ForEach(StorageCleanupPolicy.allCases, id: \.self) { policy in
                            Text(policy.displayName).tag(policy)
                        }
                    }
                    .pickerStyle(.segmented)

                    if vm.cleanupPolicy == .bySize || vm.cleanupPolicy == .byBoth {
                        HStack {
                            Text("Лимит объёма кадров:")
                            Spacer()
                            Text("\(Int(vm.maxStorageGB)) ГБ")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $vm.maxStorageGB, in: 1.0...20.0, step: 1.0)
                        Text("При превышении лимита удаляются снимки за самые старые дни.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }

                    if vm.cleanupPolicy == .byDays || vm.cleanupPolicy == .byBoth {
                        Stepper("Хранить кадры не более: \(vm.retentionDays) дней", value: $vm.retentionDays, in: 1...30)
                        Text("Кадры старше указанного количества дней удаляются.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("Текущий объём скриншотов:")
                        Spacer()
                        Text(vm.currentStorageSize.isEmpty ? "Подсчет..." : vm.currentStorageSize)
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "calendar.badge.clock")
                            .foregroundColor(.secondary)
                            .font(.system(size: 12))
                        Text("Автопроверка и очистка выполняется раз в день. Записи за текущий день никогда не удаляются.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)

                    HStack(spacing: 12) {
                        Button("Очистить сейчас по выбранному правилу") {
                            vm.runCleanupNow(appState: appState)
                        }
                    }
                } header: {
                    Text("Таймлапс и хранилище")
                }
            }
            .formStyle(.grouped)
            .padding(10)
        }
        .frame(width: 500, height: 630)
        .onAppear {
            vm.load(from: appState.settings)
        }
    }
}
