// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import Sparkle

class SettingsWindowController: NSWindowController {
    private var tabView: NSTabView!
    private var generalTab: NSView!
    private var aboutTab: NSView!
    private var themePopup: NSPopUpButton!
    private var languagePopup: NSPopUpButton!
    private var updateCheckPopup: NSPopUpButton!
    private var quitOnCloseCheckbox: NSButton!
    private var logEnabledCheckbox: NSButton!
    private var logPathField: NSTextField!
    private var editConfirmCheckbox: NSButton!
    private var versionLabel: NSTextField!
    private var copyrightLabel: NSTextField!
    private var descriptionLabel: NSTextField!
    private var nameLabel: NSTextField!
    private var githubButton: NSButton!
    private var checkUpdatesButton: NSButton!
    private var aboutCheckUpdatesButton: NSButton!

    private let labelWidth: CGFloat = 180
    private let controlWidth: CGFloat = 200
    private let rowSpacing: CGFloat = 16

    private var initialTabIndex: Int = 0

    init(tabIndex: Int = 0) {
        self.initialTabIndex = tabIndex

        let screenFrame = NSScreen.main?.visibleFrame ?? .zero
        let width: CGFloat = 550
        let height: CGFloat = 450
        let x = screenFrame.midX - width / 2
        let y = screenFrame.midY - height / 2
        let frame = NSRect(x: x, y: y, width: width, height: height)

        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L("settings.title")
        window.minSize = NSSize(width: 450, height: 350)

        super.init(window: window)

        setupUI()
        setupKeyHandlers()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(languageDidChange),
            name: .languageChanged,
            object: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        tabView = NSTabView(frame: contentView.bounds.insetBy(dx: 10, dy: 10))
        tabView.autoresizingMask = [.width, .height]

        recreateTabs()

        contentView.addSubview(tabView)
    }

    private func recreateTabs() {
        while let tab = tabView.tabViewItems.first {
            tabView.removeTabViewItem(tab)
        }

        generalTab = createGeneralTab()
        let generalItem = NSTabViewItem(identifier: "general")
        generalItem.label = L("settings.tab.general")
        generalItem.view = generalTab
        tabView.addTabViewItem(generalItem)

        aboutTab = createAboutTab()
        let aboutItem = NSTabViewItem(identifier: "about")
        aboutItem.label = L("settings.tab.about")
        aboutItem.view = aboutTab
        tabView.addTabViewItem(aboutItem)

        window?.title = L("settings.title")

        // Select the initial tab
        if initialTabIndex >= 0 && initialTabIndex < tabView.numberOfTabViewItems {
            tabView.selectTabViewItem(at: initialTabIndex)
        }
    }

    @objc private func languageDidChange() {
        recreateTabs()
    }

    func selectTab(index: Int) {
        if index >= 0 && index < tabView.numberOfTabViewItems {
            tabView.selectTabViewItem(at: index)
        }
    }

    // MARK: - Layout Helpers

    private func wrapInTopAlignedContainer(_ stack: NSStackView) -> NSView {
        let container = NSView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor)
        ])
        return container
    }

    private func makeRow(label: String, control: NSView) -> NSStackView {
        let labelField = NSTextField(labelWithString: label)
        labelField.alignment = .right
        labelField.translatesAutoresizingMaskIntoConstraints = false
        labelField.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true

        control.translatesAutoresizingMaskIntoConstraints = false

        let row = NSStackView(views: [labelField, control])
        row.orientation = .horizontal
        row.spacing = 12
        row.alignment = .centerY
        return row
    }

    private func makeVerticalStack() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = rowSpacing
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        return stack
    }

    // MARK: - General Tab

    private func createGeneralTab() -> NSView {
        let stack = makeVerticalStack()

        themePopup = NSPopUpButton()
        for theme in AppTheme.allCases {
            themePopup.addItem(withTitle: theme.displayName)
            themePopup.lastItem?.representedObject = theme
        }
        let currentTheme = ThemeManager.shared.currentTheme
        if let index = AppTheme.allCases.firstIndex(of: currentTheme) {
            themePopup.selectItem(at: index)
        }
        themePopup.target = self
        themePopup.action = #selector(themeChanged(_:))
        themePopup.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true
        stack.addArrangedSubview(makeRow(label: L("settings.theme"), control: themePopup))

        languagePopup = NSPopUpButton()
        for language in AppLanguage.allCases {
            languagePopup.addItem(withTitle: language.displayName)
            languagePopup.lastItem?.representedObject = language
        }
        let current = LocalizationManager.shared.currentLanguage
        if let index = AppLanguage.allCases.firstIndex(of: current) {
            languagePopup.selectItem(at: index)
        }
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged(_:))
        languagePopup.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true
        stack.addArrangedSubview(makeRow(label: L("settings.language"), control: languagePopup))

        updateCheckPopup = NSPopUpButton()
        let frequencies: [(key: String, interval: TimeInterval)] = [
            ("settings.updateCheck.atStartup", 0),
            ("settings.updateCheck.daily", 86400),
            ("settings.updateCheck.weekly", 604800),
            ("settings.updateCheck.monthly", 2592000),
            ("settings.updateCheck.never", -1)
        ]
        for freq in frequencies {
            updateCheckPopup.addItem(withTitle: L(freq.key))
            updateCheckPopup.lastItem?.representedObject = freq.interval
        }
        let savedInterval = UserDefaults.standard.double(forKey: "settings.updateCheckInterval")
        let selectedIndex: Int
        if savedInterval < 0 {
            selectedIndex = 4
        } else if savedInterval == 0 {
            selectedIndex = 0
        } else if savedInterval <= 86400 {
            selectedIndex = 1
        } else if savedInterval <= 604800 {
            selectedIndex = 2
        } else {
            selectedIndex = 3
        }
        updateCheckPopup.selectItem(at: selectedIndex)
        updateCheckPopup.target = self
        updateCheckPopup.action = #selector(updateCheckFrequencyChanged(_:))
        updateCheckPopup.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true

        checkUpdatesButton = NSButton(title: L("settings.updateCheck.now"), target: self, action: #selector(checkForUpdatesNow))
        let updateCheckRow = NSStackView(views: [updateCheckPopup, checkUpdatesButton])
        updateCheckRow.orientation = .horizontal
        updateCheckRow.spacing = 8
        stack.addArrangedSubview(makeRow(label: L("settings.updateCheck"), control: updateCheckRow))

        let quitOnClose = UserDefaults.standard.object(forKey: "quitOnClose") as? Bool ?? true
        quitOnCloseCheckbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(quitOnCloseChanged(_:)))
        quitOnCloseCheckbox.state = quitOnClose ? .on : .off
        stack.addArrangedSubview(makeRow(label: L("settings.quitOnClose"), control: quitOnCloseCheckbox))

        // Logging - checkbox and path on same row
        let logEnabled = UserDefaults.standard.object(forKey: "settings.logEnabled") as? Bool ?? false
        logEnabledCheckbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(logEnabledChanged(_:)))
        logEnabledCheckbox.state = logEnabled ? .on : .off

        logPathField = NSTextField()
        logPathField.isEditable = false
        logPathField.isSelectable = true
        logPathField.stringValue = (LogManager.shared.logPath as NSString).abbreviatingWithTildeInPath
        logPathField.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true

        let logRow = NSStackView(views: [logEnabledCheckbox, logPathField])
        logRow.orientation = .horizontal
        logRow.spacing = 8
        stack.addArrangedSubview(makeRow(label: L("settings.logEnabled"), control: logRow))

        // Edit confirmation
        let skipEditConfirm = UserDefaults.standard.bool(forKey: "settings.skipEditConfirm")
        editConfirmCheckbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(editConfirmChanged(_:)))
        editConfirmCheckbox.state = skipEditConfirm ? .on : .off
        stack.addArrangedSubview(makeRow(label: L("settings.skipEditConfirm"), control: editConfirmCheckbox))

        return wrapInTopAlignedContainer(stack)
    }

    // MARK: - About Tab

    private func createAboutTab() -> NSView {
        let container = NSView()

        let appIcon = NSImageView()
        if let icnsPath = Bundle.main.path(forResource: "TabloDB", ofType: "icns"),
           let image = NSImage(contentsOfFile: icnsPath) {
            appIcon.image = image
        } else if let image = NSImage(named: "NSApplicationIcon") {
            appIcon.image = image
        } else {
            appIcon.image = NSImage(systemSymbolName: "cylinder.split.1x2", accessibilityDescription: nil)
            appIcon.contentTintColor = .controlAccentColor
        }
        appIcon.translatesAutoresizingMaskIntoConstraints = false
        appIcon.widthAnchor.constraint(equalToConstant: 80).isActive = true
        appIcon.heightAnchor.constraint(equalToConstant: 80).isActive = true
        container.addSubview(appIcon)

        nameLabel = NSTextField(labelWithString: "TabloDB")
        nameLabel.font = .systemFont(ofSize: 22, weight: .semibold)
        nameLabel.alignment = .center
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(nameLabel)

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        versionLabel = NSTextField(labelWithString: "\(L("settings.about.version")) \(version)")
        versionLabel.alignment = .center
        versionLabel.textColor = .secondaryLabelColor
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(versionLabel)

        copyrightLabel = NSTextField(labelWithString: L("settings.about.copyright"))
        copyrightLabel.alignment = .center
        copyrightLabel.textColor = .secondaryLabelColor
        copyrightLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(copyrightLabel)

        descriptionLabel = NSTextField(wrappingLabelWithString: L("settings.about.description"))
        descriptionLabel.alignment = .center
        descriptionLabel.textColor = .secondaryLabelColor
        descriptionLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(descriptionLabel)

        githubButton = NSButton(title: "github.com/J-Liu/TabloDB", target: self, action: #selector(openGitHub))
        githubButton.bezelStyle = .rounded
        githubButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(githubButton)

        aboutCheckUpdatesButton = NSButton(title: L("settings.about.checkUpdates"), target: self, action: #selector(checkForUpdatesNow))
        aboutCheckUpdatesButton.bezelStyle = .rounded
        aboutCheckUpdatesButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(aboutCheckUpdatesButton)

        let licenseButton = NSButton(title: L("settings.about.license"), target: self, action: #selector(showLicense))
        licenseButton.bezelStyle = .rounded
        licenseButton.translatesAutoresizingMaskIntoConstraints = false

        let noticeButton = NSButton(title: L("settings.about.notice"), target: self, action: #selector(showNotice))
        noticeButton.bezelStyle = .rounded
        noticeButton.translatesAutoresizingMaskIntoConstraints = false

        let buttonRow = NSStackView(views: [licenseButton, noticeButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 16
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(buttonRow)

        NSLayoutConstraint.activate([
            appIcon.topAnchor.constraint(equalTo: container.topAnchor, constant: 40),
            appIcon.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            nameLabel.topAnchor.constraint(equalTo: appIcon.bottomAnchor, constant: 16),
            nameLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            versionLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 8),
            versionLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            copyrightLabel.topAnchor.constraint(equalTo: versionLabel.bottomAnchor, constant: 8),
            copyrightLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            descriptionLabel.topAnchor.constraint(equalTo: copyrightLabel.bottomAnchor, constant: 16),
            descriptionLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 40),
            descriptionLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -40),
            descriptionLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            githubButton.topAnchor.constraint(equalTo: descriptionLabel.bottomAnchor, constant: 24),
            githubButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            aboutCheckUpdatesButton.topAnchor.constraint(equalTo: githubButton.bottomAnchor, constant: 12),
            aboutCheckUpdatesButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            buttonRow.topAnchor.constraint(equalTo: aboutCheckUpdatesButton.bottomAnchor, constant: 12),
            buttonRow.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            buttonRow.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -20)
        ])

        return container
    }

    private func setupKeyHandlers() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.window?.isVisible == true else { return event }

            // If there's an attached sheet, handle shortcuts for sheet
            if let sheet = self.window?.attachedSheet {
                // ESC key - close sheet
                if event.keyCode == 53 {
                    self.window?.endSheet(sheet)
                    return nil
                }
                // Cmd+W - close sheet
                if event.type == .keyDown && event.modifierFlags.contains(.command) && event.keyCode == 13 {
                    self.window?.endSheet(sheet)
                    return nil
                }
                // Let other events pass to sheet
                return event
            }

            // ESC key
            if event.keyCode == 53 {
                self.window?.close()
                return nil
            }

            // Cmd+W
            if event.type == .keyDown && event.modifierFlags.contains(.command) && event.keyCode == 13 {
                self.window?.close()
                return nil
            }

            return event
        }
    }

    @objc private func themeChanged(_ sender: NSPopUpButton) {
        guard let selected = sender.selectedItem?.representedObject as? AppTheme else { return }
        ThemeManager.shared.currentTheme = selected
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        guard let selected = sender.selectedItem?.representedObject as? AppLanguage else { return }
        LocalizationManager.shared.currentLanguage = selected
    }

    @objc private func updateCheckFrequencyChanged(_ sender: NSPopUpButton) {
        guard let interval = sender.selectedItem?.representedObject as? TimeInterval else { return }
        UserDefaults.standard.set(interval, forKey: "settings.updateCheckInterval")
        // Note: The new check logic is handled in AppDelegate.configureUpdateCheck()
        // which is called on app launch. Changing this setting will take effect on next launch.
    }

    @objc private func checkForUpdatesNow() {
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.updaterController.checkForUpdates(nil)
        }
    }

    @objc private func quitOnCloseChanged(_ sender: NSButton) {
        let shouldQuit = sender.state == .off
        UserDefaults.standard.set(!shouldQuit, forKey: "quitOnClose")
    }

    @objc private func logEnabledChanged(_ sender: NSButton) {
        let enabled = sender.state == .on
        LogManager.shared.isEnabled = enabled
        logPathField.stringValue = (LogManager.shared.logPath as NSString).abbreviatingWithTildeInPath
    }

    @objc private func editConfirmChanged(_ sender: NSButton) {
        let skipConfirm = sender.state == .on
        UserDefaults.standard.set(skipConfirm, forKey: "settings.skipEditConfirm")
    }

    @objc private func openGitHub() {
        if let url = URL(string: "https://github.com/J-Liu/TabloDB") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showLicense() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 350))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)

        let licenseText = """
GNU AFFERO GENERAL PUBLIC LICENSE
Version 3, 19 November 2007

Copyright (C) 2007 Free Software Foundation, Inc.
Copyright (C) 2026 Jia Liu

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as published
by the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
GNU Affero General Public License for more details.

Full license text:
https://github.com/J-Liu/TabloDB/blob/main/LICENSE
"""

        let attributedString = NSMutableAttributedString(string: licenseText, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.labelColor
        ])

        let urlRange = (licenseText as NSString).range(of: "https://github.com/J-Liu/TabloDB/blob/main/LICENSE")
        attributedString.addAttribute(.link, value: "https://github.com/J-Liu/TabloDB/blob/main/LICENSE", range: urlRange)
        attributedString.addAttribute(.foregroundColor, value: NSColor.linkColor, range: urlRange)

        textView.textStorage?.setAttributedString(attributedString)
        textView.textContainerInset = NSSize(width: 8, height: 8)

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 370))
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let alert = NSAlert()
        alert.messageText = L("settings.about.license")
        alert.accessoryView = scrollView
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window!)
    }

    @objc private func showNotice() {
        let notice = """
TabloDB - A native macOS database GUI
Copyright 2026 Jia Liu

This product includes software developed by Jia Liu.

The original TabloDB project and its contributors must be credited
in any redistribution or derivative work. This attribution notice must
be retained in all copies or substantial portions of the software.
"""

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 200))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: 13, weight: .regular)
        textView.string = notice
        textView.textContainerInset = NSSize(width: 8, height: 8)

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 220))
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let alert = NSAlert()
        alert.messageText = L("settings.about.notice")
        alert.accessoryView = scrollView
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window!)
    }
}
