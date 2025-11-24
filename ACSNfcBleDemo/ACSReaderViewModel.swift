//
//  MainViewModel.swift
//  Deadzone
//
//  Created by 12345 on 23/10/25.
//  Copyright © 2025 12345. All rights reserved.
//

import SwiftUI
import SmartCardIO
import ACSSmartCardIO
import UIKit
import CoreBluetooth
import Combine

class ACSReaderViewModel: NSObject, ObservableObject {
    
  
    
    @Published var terminals: [CardTerminal] = []
    @Published var terminal: CardTerminal?
    @Published var statusText: String = "Ready to scan for devices"
    @Published var deviceNameText: String = "No device selected"
    @Published var deviceStatusText: String = "Tap scan to find devices"
    @Published var cardDataText: String = "Waiting for card data..."
    @Published var bluetoothStatusColor: Color = .red
    @Published var showingTerminalList = false
    @Published var showingAlert = false
    @Published var alertTitle = ""
    @Published var alertMessage = ""
    @Published var connectionState: ConnectionState = .disconnected
    @Published var shouldPopView: Bool = false
    
    enum ConnectionState {
        case disconnected
        case connecting
        case connected
    }
    
    let manager = BluetoothSmartCard.shared.manager
    let factory = BluetoothSmartCard.shared.factory
    let cardStateMonitor = CardStateMonitor.shared
    
    var firstRun = true
    private var connectionMonitorTimer: Timer?
    
    private let connectedDeviceNameKey = "ConnectedDeviceName"
    private let isDeviceConnectedKey = "IsDeviceConnected"
    
    var isDeviceConnected: Bool {
        get { UserDefaults.standard.bool(forKey: isDeviceConnectedKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: isDeviceConnectedKey)
            DispatchQueue.main.async {
                self.connectionState = newValue ? .connected : .disconnected
            }
        }
    }
    
    var connectedDeviceName: String? {
        get { UserDefaults.standard.string(forKey: connectedDeviceNameKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: connectedDeviceNameKey)
            objectWillChange.send()
        }
    }
    
    override init() {
        super.init()
        setupBluetooth()
        setupCardMonitor()
        restoreConnectionState()
    }
    
    deinit {
        connectionMonitorTimer?.invalidate()
        if let terminal = terminal {
            cardStateMonitor.removeTerminal(terminal)
        }
    }
    
    func setupBluetooth() {
        manager.delegate = self
        updateStatusForBluetoothState()
    }
    
    func setupCardMonitor() {
        cardStateMonitor.delegate = self
    }
    
    func markAsConnected() {
        guard let terminal = terminal else { return }
        
        connectionState = .connected
        isDeviceConnected = true
        connectedDeviceName = terminal.name
        
        updateDeviceDisplay(name: terminal.name, status: "Bluetooth connected!")
        updateBluetoothStatusIcon()
        
        cardStateMonitor.addTerminal(terminal)
        startConnectionMonitoring()
    }
    
    func restoreConnectionState() {
        guard let savedDeviceName = connectedDeviceName,
              isDeviceConnected else {
            
            isDeviceConnected = false
            connectedDeviceName = nil
            
            updateDeviceDisplay(
                name: "No device selected",
                status: "Tap scan to find devices"
            )
            updateBluetoothStatusIcon()
            return
        }
        
        updateDeviceDisplay(name: savedDeviceName, status: "Checking connection...")
        
        let terminals = factory.terminals()
        var foundTerminal: CardTerminal?
        
        do {
            let list = try terminals.list()
            for t in list where t.name == savedDeviceName {
                foundTerminal = t
                break
            }
        } catch {
            GeneralUtils.log("Error listing terminals: \(error)")
        }
        
        guard let found = foundTerminal else {
            isDeviceConnected = false
            connectedDeviceName = nil
            
            updateDeviceDisplay(
                name: savedDeviceName,
                status: "Previously connected (not found)"
            )
            updateCardData("Device not found. Please scan and reconnect.")
            updateBluetoothStatusIcon()
            return
        }
        
        terminal = found
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                _ = try self.manager.terminalType(terminal: found)
                DispatchQueue.main.async {
                    self.markAsConnected()
                    self.updateCardData("Reconnected to device. Waiting for card...")
                }
            } catch {
                DispatchQueue.main.async {
                    self.updateDeviceDisplay(
                        name: savedDeviceName,
                        status: "Connection check failed"
                    )
                    self.updateCardData("Unable to verify connection. Device may be disconnected.")
                }
            }
        }
    }
    
    func checkAndRestoreConnection() {
        if isDeviceConnected, let terminal = terminal {
            DispatchQueue.global().async {
                do {
                    _ = try self.manager.terminalType(terminal: terminal)
                    DispatchQueue.main.async {
                        if self.connectionState != .connected {
                            self.markAsConnected()
                        }
                    }
                } catch {
                    GeneralUtils.log("Connection verification failed")
                }
            }
        } else {
            restoreConnectionState()
        }
    }
    
    func updateDeviceDisplay(name: String, status: String) {
        DispatchQueue.main.async {
            self.deviceNameText = name
            self.deviceStatusText = status
        }
    }
    
    func updateStatusForBluetoothState() {
        var message = "Ready to scan for devices"
        
        switch manager.centralManager.state {
        case .unknown, .resetting:
            message = "Bluetooth is starting up..."
        case .unsupported:
            message = "Bluetooth not supported"
        case .unauthorized:
            message = "Bluetooth access denied"
        case .poweredOff:
            message = "Please turn on Bluetooth"
        case .poweredOn:
            message = "Ready to scan for devices"
        @unknown default:
            message = "Bluetooth status unknown"
        }
        
        DispatchQueue.main.async {
            self.statusText = message
        }
    }
    
    func updateCardData(_ text: String) {
        DispatchQueue.main.async {
            self.cardDataText = text
        }
    }
    
    func updateBluetoothStatusIcon() {
        DispatchQueue.main.async {
            let connected = self.isDeviceConnected &&
                (self.connectedDeviceName?.lowercased().contains("acs") == true)
            
            self.bluetoothStatusColor = connected ? .green : .red
        }
    }
    
    func handleDisconnection() {
        connectionMonitorTimer?.invalidate()
        connectionMonitorTimer = nil
        
        DispatchQueue.main.async {
            GeneralUtils.log("Handling disconnection")
            
            self.connectionState = .disconnected
            self.isDeviceConnected = false
            self.connectedDeviceName = nil
            
            let deviceName = self.terminal?.name ?? "No device selected"
            self.updateDeviceDisplay(name: deviceName, status: "Bluetooth disconnected")
            self.updateBluetoothStatusIcon()
            self.updateCardData("Bluetooth device disconnected. Please reconnect.")
            
            if let terminal = self.terminal {
                self.cardStateMonitor.removeTerminal(terminal)
            }
        }
    }
    
    private func startConnectionMonitoring() {
        connectionMonitorTimer?.invalidate()
        connectionMonitorTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.checkConnectionStatus()
        }
    }
    
    private func checkConnectionStatus() {
        guard isDeviceConnected, let terminal = terminal else {
            connectionMonitorTimer?.invalidate()
            return
        }
        
        DispatchQueue.global(qos: .utility).async {
            do {
                _ = try self.manager.batteryLevel(terminal: terminal, timeout: 2000)
                GeneralUtils.log("Device connected")
            } catch {
                GeneralUtils.log("Connection lost: \(error.localizedDescription)")
                self.handleDisconnection()
            }
        }
    }
    
    func scanButtonTapped() {
        if manager.centralManager.state == .poweredOff {
            showAlert(title: "Bluetooth Off", message: "Please turn on Bluetooth to scan for devices.")
            return
        }
        showingTerminalList = true
    }
    
    func startScan(terminalType: BluetoothTerminalManager.TerminalType) {
        manager.startScan(terminalType: terminalType)
    }
    
    func stopScan() {
        manager.stopScan()
    }
    
    func connectButtonTapped() {
        guard let terminal = terminal else {
            showAlert(title: "No Device", message: "Please select a device first")
            return
        }
        
        if manager.centralManager.state == .poweredOff {
            showAlert(title: "Bluetooth Off", message: "Please turn on Bluetooth to scan for devices.")
            return
        }
        
        connectionState = .connecting
        updateDeviceDisplay(name: terminal.name, status: "Connecting...")
        
        DispatchQueue.global().async {
            do {
                _ = try self.manager.terminalType(terminal: terminal)
                let battery = try self.manager.batteryLevel(terminal: terminal, timeout: 2000)
               GeneralUtils.log("Battery level: \(battery)%")
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    self.markAsConnected()
                    self.updateCardData("Bluetooth connected! Waiting for card...")
                    self.showAlert(title: "Success", message: "Connected to \(terminal.name)")
                }
                
            } catch {
                DispatchQueue.main.async {
                    self.connectionState = .disconnected
                    self.updateDeviceDisplay(name: terminal.name, status: "Connection failed")
                    self.showAlert(title: "Connection Error", message: "Please turn on the device and try again.")
                }
            }
        }
    }
    
    func disconnectButtonTapped() {
        guard let terminal = terminal else {
            showAlert(title: "No Device", message: "No device is currently connected")
            return
        }
        
        guard isDeviceConnected else {
            showAlert(title: "Not Connected", message: "Device is already disconnected")
            return
        }
        
        updateDeviceDisplay(name: terminal.name, status: "Disconnecting...")
        stopScan()
        
        DispatchQueue.global().async {
            do {
                try self.manager.disconnect(terminal: terminal)
             GeneralUtils.log("ACS SDK disconnect call succeeded")
                
                DispatchQueue.main.async {
                    self.handleDisconnection()
                    self.showAlert(title: "Disconnected", message: "\(terminal.name) has been disconnected")
                }
                
            } catch {
                DispatchQueue.main.async {
                    GeneralUtils.log("Error during disconnect: \(error.localizedDescription)")
                    self.handleDisconnection()
                    self.showAlert(title: "Disconnect Error", message: "An error occurred while disconnecting.")
                }
            }
        }
    }
    
    func readCardData(from terminal: CardTerminal) {
        guard isDeviceConnected else {
            updateCardData("Bluetooth not connected. Please connect first.")
            return
        }
        
        DispatchQueue.global().async {
            do {
                let card = try terminal.connect(protocolString: "*")
                
                let atrString = self.hexString(from: [UInt8](card.atr.bytes))
                
                var cardInfo = "Card detected!\n\nATR: \(atrString)\n\n"
                
                let command = try CommandAPDU(cla: 0xFF, ins: 0xCA, p1: 0x00, p2: 0x00, ne: 0)
                let response = try card.basicChannel().transmit(apdu: command)
                
                if response.sw == 0x9000 {
                    let uid = self.hexString(from: [UInt8](response.data))
                    cardInfo += "Card UID: \(uid)\n"
                } else {
                    let code = String(format: "0x%04X", response.sw)
                    cardInfo += "Status: Card read (UID not available - Status: \(code))\n"
                }
                
                cardInfo += "\nCard successfully read!"
                
                self.updateCardData(cardInfo)
                try card.disconnect(reset: false)
                
            } catch {
               GeneralUtils.log("Card read error: \(error.localizedDescription)")
                self.updateCardData("Error reading card:\n\(error.localizedDescription)")
            }
        }
    }
    
    private func hexString(from bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
    
    func didSelectTerminal(_ terminal: CardTerminal) {
        if let old = self.terminal {
            cardStateMonitor.removeTerminal(old)
        }
        
        self.terminal = terminal
        self.connectionState = .disconnected
        self.isDeviceConnected = false
        self.connectedDeviceName = nil
        
        updateDeviceDisplay(name: terminal.name, status: "Ready to connect")
        updateBluetoothStatusIcon()
        updateCardData("Waiting for Bluetooth connection...")
    }
    
    func showAlert(title: String, message: String) {
        DispatchQueue.main.async {
            self.alertTitle = title
            self.alertMessage = message
            self.showingAlert = true
        }
    }
}

extension ACSReaderViewModel: BluetoothTerminalManagerDelegate {
    
    func bluetoothTerminalManagerDidUpdateState(_ manager: BluetoothTerminalManager) {
        updateStatusForBluetoothState()
        
        var alert = ""
        
        switch manager.centralManager.state {
        case .unknown, .resetting:
            alert = "Bluetooth is initializing. Please wait."
        case .unsupported:
            alert = "This device does not support Bluetooth Low Energy."
        case .unauthorized:
            alert = "This app is not authorized to use Bluetooth."
        case .poweredOff:
            alert = firstRun ? "" : "Turn on Bluetooth in Settings to use the reader."
            if isDeviceConnected {
                handleDisconnection()
            }
        default:
            break
        }
        
        if !alert.isEmpty {
            showAlert(title: "Bluetooth", message: alert)
        }
        
        firstRun = false
    }
    
    func bluetoothTerminalManager(_ manager: BluetoothTerminalManager, didDiscover terminal: CardTerminal) {
        DispatchQueue.main.async {
            if !self.terminals.contains(where: { $0 === terminal }) {
                self.terminals.append(terminal)
            }
        }
    }
    
    func bluetoothTerminalManager(_ manager: BluetoothTerminalManager, didDisconnect terminal: CardTerminal) {
        GeneralUtils.log("didDisconnect: \(terminal.name)")
        handleDisconnection()
    }
}

extension ACSReaderViewModel: CardStateMonitorDelegate {
    
    func cardStateMonitor(_ monitor: CardStateMonitor,
                          didExtractNDEFData ndefData: [UInt8],
                          from terminal: SmartCardIO.CardTerminal) {
        GeneralUtils.log("NDEF Data: \(ndefData)")
    }
    
    func cardStateMonitor(_ monitor: CardStateMonitor,
                          didChangeState terminal: CardTerminal,
                          prevState: CardStateMonitor.CardState,
                          currState: CardStateMonitor.CardState) {
        
        guard isDeviceConnected else { return }
        
        switch currState {
        case .present:
            updateCardData("Card detected! Reading data...")
            readCardData(from: terminal)
            
        case .absent:
            updateCardData("Card removed. Waiting for next card...")
            
        case .unknown:
            updateCardData("Connection issue detected. Checking...")
            checkConnectionStatus()
        }
    }
}
