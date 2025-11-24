import SwiftUI
import ACSSmartCardIO
import SmartCardIO
import CoreBluetooth

struct ACSReaderView: View {
    
    @StateObject private var viewModel = ACSReaderViewModel()
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        ZStack {
            // Background
            LinearGradient(
                colors: [Color(hex: "0F172A"), Color(hex: "1E293B")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            VStack(spacing: 0) {
                
                headerSection
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        
                        connectionStatusCard
                            .padding(.top, 24)
                        
                        if viewModel.terminal != nil || viewModel.connectionState == .connected {
                            deviceInfoCard
                        }
                        
                        if viewModel.connectionState == .disconnected && viewModel.terminal == nil {
                            instructionsCard
                        }
                        
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 140)
                }
                
                Spacer()
            }
            
            VStack {
                Spacer()
                floatingActionButtons
                    .padding(.horizontal, 20)
                    .padding(.bottom, 40)
            }
        }
        .navigationBarBackButtonHidden(true)
        .onAppear { viewModel.checkAndRestoreConnection() }
        .sheet(isPresented: $viewModel.showingTerminalList) {
            CustomTerminalListView(viewModel: viewModel)
        }
        .alert(viewModel.alertTitle, isPresented: $viewModel.showingAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage)
        }
    }
    
    private var headerSection: some View {
        VStack(spacing: 20) {
            
       
            VStack(spacing: 12) {
                Text("ACS NFC DEMO")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(.white)
                
                Text("Card Reader Management")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white.opacity(0.7))
            }
        }
    }
    
    private var connectionStatusCard: some View {
        VStack(spacing: 24) {
            
            ZStack {
                Circle()
                    .stroke(bluetoothStatusColor.opacity(0.2), lineWidth: 3)
                    .frame(width: 120, height: 120)
                    .scaleEffect(viewModel.connectionState == .connecting ? 1.3 : 1.0)
                    .opacity(viewModel.connectionState == .connecting ? 0 : 1)
                    .animation(.easeOut(duration: 1.5).repeatForever(autoreverses: false),
                               value: viewModel.connectionState)
                
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [bluetoothStatusColor.opacity(0.3),
                                     bluetoothStatusColor.opacity(0.1)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)
                
                Image(systemName: bluetoothIconName)
                    .font(.system(size: 40, weight: .medium))
                    .foregroundColor(bluetoothStatusColor)
            }
            
            VStack(spacing: 10) {
                Text(connectionStatusTitle)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                
                Text(connectionStatusSubtitle)
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    private var deviceInfoCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(hex: "3B82F6").opacity(0.2))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(Color(hex: "3B82F6"))
                    )
                
                Text("Device Information")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
                
                Spacer()
            }
            
            Divider().background(Color.white.opacity(0.1))
            
            VStack(spacing: 16) {
                infoRow(
                    icon: "cpu",
                    title: "Device Name",
                    value: viewModel.deviceNameText,
                    color: Color(hex: "8B5CF6")
                )
                
                infoRow(
                    icon: "link",
                    title: "Connection",
                    value: viewModel.deviceStatusText,
                    color: Color(hex: "10B981")
                )
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    private func infoRow(icon: String, title: String, value: String, color: Color) -> some View {
        HStack(spacing: 16) {
            
            RoundedRectangle(cornerRadius: 8)
                .fill(color.opacity(0.2))
                .frame(width: 36, height: 36)
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(color)
                )
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.5))
                
                Text(value)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
            }
            
            Spacer()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.03))
        )
    }
    
    private var instructionsCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(hex: "F59E0B").opacity(0.2))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: "lightbulb.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(Color(hex: "F59E0B"))
                    )
                
                Text("Getting Started")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
            }
            
            Divider().background(Color.white.opacity(0.1))
            
            VStack(alignment: .leading, spacing: 16) {
                instructionStep(number: "1", text: "Tap 'Scan for Device' to find nearby readers", color: Color(hex: "3B82F6"))
                instructionStep(number: "2", text: "Select your ACS reader from the list", color: Color(hex: "8B5CF6"))
                instructionStep(number: "3", text: "Tap 'Connect' to establish connection", color: Color(hex: "10B981"))
                instructionStep(number: "4", text: "Start reading cards once connected", color: Color(hex: "F59E0B"))
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    private func instructionStep(number: String, text: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 16) {
            
            Circle()
                .fill(color.opacity(0.2))
                .frame(width: 32, height: 32)
                .overlay(
                    Text(number)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(color)
                )
            
            Text(text)
                .font(.system(size: 15))
                .foregroundColor(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            
            Spacer()
        }
    }
    
    private var floatingActionButtons: some View {
        VStack(spacing: 12) {
            switch viewModel.connectionState {
            case .disconnected:
                if viewModel.terminal != nil { connectButton }
                scanButton
            case .connecting: connectingButton
            case .connected: disconnectButton
            }
        }
    }
    
    // MARK: - Buttons
    
    private var scanButton: some View {
        Button(action: {
            if viewModel.manager.centralManager.state == .poweredOff {
                viewModel.showAlert(
                    title: "Bluetooth Off",
                    message: "Please turn on Bluetooth to scan for devices."
                )
                return
            }
            viewModel.startScan(terminalType: .acr1255uj1v2)
            viewModel.showingTerminalList = true
        }) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                Text("Search for Device")
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, maxHeight: 56)
            .background(
                LinearGradient(
                    colors: [Color(hex: "3B82F6"), Color(hex: "2563EB")],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .cornerRadius(16)
            .shadow(color: Color(hex: "3B82F6").opacity(0.3),
                    radius: 12, x: 0, y: 6)
        }
    }
    
    private var connectButton: some View {
        Button(action: { viewModel.connectButtonTapped() }) {
            HStack(spacing: 12) {
                Image(systemName: "link")
                Text("Connect to Device")
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, maxHeight: 56)
            .background(
                LinearGradient(
                    colors: [Color(hex: "10B981"), Color(hex: "059669")],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .cornerRadius(16)
            .shadow(color: Color(hex: "10B981").opacity(0.3),
                    radius: 12, x: 0, y: 6)
        }
    }
    
    private var disconnectButton: some View {
        Button(action: { viewModel.disconnectButtonTapped() }) {
            HStack(spacing: 12) {
                Image(systemName: "link.slash")
                Text("Disconnect Device")
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, maxHeight: 56)
            .background(
                LinearGradient(
                    colors: [Color(hex: "EF4444"), Color(hex: "DC2626")],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .cornerRadius(16)
            .shadow(color: Color(hex: "EF4444").opacity(0.3),
                    radius: 12, x: 0, y: 6)
        }
    }
    
    private var connectingButton: some View {
        HStack(spacing: 12) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: .white))
            
            Text("Connecting...")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: 56)
        .background(
            LinearGradient(
                colors: [Color(hex: "F59E0B"), Color(hex: "D97706")],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .cornerRadius(16)
        .shadow(color: Color(hex: "F59E0B").opacity(0.3),
                radius: 12, x: 0, y: 6)
    }
    
    // MARK: - Status Labels
    
    private var bluetoothStatusColor: Color {
        switch viewModel.connectionState {
        case .disconnected: return Color(hex: "6B7280")
        case .connecting:   return Color(hex: "F59E0B")
        case .connected:    return Color(hex: "10B981")
        }
    }
    
    private var bluetoothIconName: String {
        switch viewModel.connectionState {
        case .connected: return "checkmark.circle.fill"
        case .connecting: return "antenna.radiowaves.left.and.right"
        case .disconnected: return "antenna.radiowaves.left.and.right.slash"
        }
    }
    
    private var connectionStatusTitle: String {
        switch viewModel.connectionState {
        case .disconnected:
            return viewModel.terminal == nil ? "No Device Selected" : "Ready to Connect"
        case .connecting: return "Connecting..."
        case .connected: return "Connected"
        }
    }
    
    private var connectionStatusSubtitle: String {
        switch viewModel.connectionState {
        case .disconnected:
            return viewModel.terminal == nil ? "Scan to find available devices" : "Tap connect to establish connection"
        case .connecting:
            return "Establishing secure connection"
        case .connected:
            return "Device is ready for card operations"
        }
    }
}



// MARK: - Color Extension for Hex Support

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
