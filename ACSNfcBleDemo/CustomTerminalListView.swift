//
//  CustomTerminalListView.swift
//  ACSNfcBleDemo
//
//  Created by 12345 on 24/11/25.
//

import SwiftUI
import SmartCardIO
import ACSSmartCardIO
struct CustomTerminalListView: View {
    @ObservedObject var viewModel: ACSReaderViewModel
    @Environment(\.dismiss) var dismiss
    

    
    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "0F172A"), Color(hex: "1E293B")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
                
                VStack(spacing: 0) {
                    headerSection
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                    
                    if viewModel.terminals.isEmpty {
                        emptyStateView
                    } else {
                        terminalListContent
                    }
                    
                    Spacer()
                }
                
                VStack {
                    Spacer()
                    cancelButton
                        .padding(.horizontal, 20)
                        .padding(.bottom, 40)
                }
            }
            .navigationBarHidden(true)
            .onAppear {
                viewModel.terminals.removeAll()
                viewModel.startScan(terminalType: .acr1255uj1v2)
            }
            .onDisappear {
                viewModel.stopScan()
            }
        }
    }
    
    private var headerSection: some View {
        VStack(spacing: 20) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(hex: "3B82F6").opacity(0.2))
                        .frame(width: 44, height: 44)
                    
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(Color(hex: "3B82F6"))
                }
                
                Spacer()
                
                if !viewModel.terminals.isEmpty {
                    Text("\(viewModel.terminals.count) found")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white.opacity(0.6))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.1))
                        )
                }
            }
            
            VStack(alignment: .leading, spacing: 8) {
                Text("Available Terminals")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)
                
                Text("Select a device to connect")
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            Divider()
                .background(Color.white.opacity(0.1))
        }
    }
    
    private var terminalListContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                ForEach(Array(viewModel.terminals.enumerated()), id: \.offset) { index, terminal in
                    terminalRow(for: terminal)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 120)
        }
    }
    
    private func terminalRow(for terminal: CardTerminal) -> some View {
        Button(action: {
            viewModel.didSelectTerminal(terminal)
            viewModel.stopScan()
            dismiss()
        }) {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(isSelected(terminal) ? Color(hex: "10B981").opacity(0.2) : Color(hex: "3B82F6").opacity(0.2))
                        .frame(width: 52, height: 52)
                    
                    if isSelected(terminal) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundColor(Color(hex: "10B981"))
                    } else {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(Color(hex: "3B82F6"))
                    }
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Text(terminal.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                    
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(hex: "10B981"))
                            .frame(width: 8, height: 8)
                        
                        Text("Available")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
                
                Spacer()
                
                if isSelected(terminal) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(Color(hex: "10B981"))
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .stroke(
                                isSelected(terminal) ? Color(hex: "10B981") : Color.white.opacity(0.1),
                                lineWidth: isSelected(terminal) ? 2 : 1
                            )
                    )
            )
        }
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 28) {
            Spacer()
            
            ZStack {
                Circle()
                    .fill(Color(hex: "3B82F6").opacity(0.1))
                    .frame(width: 140, height: 140)
                
                Circle()
                    .fill(Color(hex: "3B82F6").opacity(0.2))
                    .frame(width: 100, height: 100)
                
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundColor(Color(hex: "3B82F6"))
            }
            
            VStack(spacing: 12) {
                Text("Scanning for Devices")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                
Text("Make sure your ACS device is powered on,\nin pairing mode, and within range")
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: Color(hex: "3B82F6")))
                .scaleEffect(1.3)
                .padding(.top, 12)
            
            Spacer()
        }
        .padding(.horizontal, 20)
    }
    
    private var cancelButton: some View {
        VStack(spacing: 12) {
            if viewModel.terminals.isEmpty {
                Button(action: {
                    viewModel.terminals.removeAll()
                    viewModel.startScan(terminalType: .acr1255uj1)
                }) {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 18, weight: .semibold))
                        
                        Text("Retry Scan")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(hex: "3B82F6").opacity(0.2))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(Color(hex: "3B82F6"), lineWidth: 1)
                            )
                    )
                }
            }
            
            Button(action: {
                viewModel.stopScan()
                dismiss()
            }) {
                HStack(spacing: 12) {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .semibold))
                    
                    Text("Cancel")
                        .font(.system(size: 17, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.white.opacity(0.1))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                        )
                )
            }
        }
    }
    
    private func isSelected(_ terminal: CardTerminal) -> Bool {
        guard let selectedTerminal = viewModel.terminal else { return false }
        return selectedTerminal.name == terminal.name
    }
}
