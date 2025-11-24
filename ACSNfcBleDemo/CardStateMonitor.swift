

import Foundation
import SmartCardIO

final class CardStateMonitor {

    /// The card state
    enum CardState: Int {

        /// The card state is unknown.
        case unknown

        /// The card state is absent.
        case absent

        /// The card state is present.
        case present
    }
    
    /// Card type identification
    enum CardType {
        case ntag213
        case mifare
        case fujitsuISO7816
        case iso7816Generic
        case unknown
    }

    /// Returns the shared instance of `CardStateMonitor`.
    static let shared = CardStateMonitor()

    /// The delegate object you want to receive card state monitor events.
    var delegate: CardStateMonitorDelegate?

    private var terminals = [String: CardTerminal]()
    private var threads = [String: Thread]()

    /// Creates an instance of `CardStateMonitor`.
    private init() {
    }

    /// Returns `true` if the terminal is enabled.
    ///
    /// - Parameter terminal: the terminal
    /// - Returns: `true` if the terminal is enabled
    func isTerminalEnabled(_ terminal: CardTerminal) -> Bool {
        return terminals[terminal.name] != nil
    }

    /// Adds the terminal to the monitor.
    ///
    /// - Parameter terminal: the terminal
    func addTerminal(_ terminal: CardTerminal) {
        if !isTerminalEnabled(terminal) {

            // Create a thread for card detection.
            let thread = Thread(target: self,
                                selector:#selector(detectCard(param:)),
                                object: terminal)

            // Store the thread.
            threads[terminal.name] = thread

            // Store the terminal.
            terminals[terminal.name] = terminal

            // Start the card detection.
            thread.start()
        }
    }

    /// Removes the terminal from the monitor.
    ///
    /// - Parameter terminal: the terminal
    func removeTerminal(_ terminal: CardTerminal) {
        if isTerminalEnabled(terminal) {

            // Terminate the thread.
            if let thread = threads[terminal.name] {

                thread.cancel()
                threads[terminal.name] = nil
            }

            // Remove the terminal.
            terminals[terminal.name] = nil
        }
    }

    @objc private func detectCard(param: Any?) {

        let terminal = param as! CardTerminal

        #if DEBUG
        print("\(#function) Enter: \(terminal.name)")
        #endif

        var prevState = CardState.unknown
        while !Thread.current.isCancelled {

            // Get the current state.
            var currState: CardState
            do {
                currState = try terminal.isCardPresent() ? .present : .absent
            } catch {
                currState = .unknown
            }

            // Break if the thread is cancelled.
            if Thread.current.isCancelled {
                break
            }

            // Report the current state if the state is changed.
            if currState != prevState {
                // Extract NDEF data when card becomes present
                if currState == .present {
                    GeneralUtils.log("Card detected - Starting NDEF extraction")
                    extractNDEFData(from: terminal)
                }
                
                delegate?.cardStateMonitor(self,
                                           didChangeState: terminal,
                                           prevState: prevState,
                                           currState: currState)
            }

            // Update the previous state.
            prevState = currState

            // Wait for the change.
            do {
                if currState == .absent {
                    _ = try terminal.waitForCardPresent(timeout: 1000)
                } else if currState == .present {
                    _ = try terminal.waitForCardAbsent(timeout: 1000)
                } else {
                    Thread.sleep(forTimeInterval: 0.5)  // 500 ms
                }
            } catch {
                print("\(#function) Error: \(error.localizedDescription)")
            }
        }

        #if DEBUG
        print("\(#function) Exit: \(terminal.name)")
        #endif
    }
    
    // MARK: - Card Type Identification
    
    /// Identify card type based on ATR (Answer To Reset)
    private func identifyCardType(atr: ATR) -> CardType {
        let atrBytes = atr.bytes
        let atrHex = atrBytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        GeneralUtils.log("Analyzing ATR: \(atrHex)")
        
        // Fujitsu ISO 7816 smartcards typically have specific ATR patterns
        // Common Fujitsu ATR patterns (these may vary by card model)
        let fujitsuPatterns: [[UInt8]] = [
            [0x3B, 0x7F, 0x96], // Fujitsu MB86RF series
            [0x3B, 0x7D, 0x94], // Fujitsu MB86RF204
            [0x3B, 0x67, 0x00], // Fujitsu Crypto cards
            [0x3B, 0x6E, 0x00]  // Other Fujitsu variants
        ]
        
        // Check for Fujitsu patterns
        for pattern in fujitsuPatterns {
            if atrBytes.count >= pattern.count {
                let prefix = Array(atrBytes.prefix(pattern.count))
                if prefix == pattern {
                    GeneralUtils.log("Detected Fujitsu ISO 7816 smartcard")
                    return .fujitsuISO7816
                }
            }
        }
        
        // Check for NTAG213 (NFC Forum Type 2 Tag)
        // NTAG213 typically has ATR: 3B 8F 80 01 80 4F 0C A0 00 00 03 06 03 00 03 00 00 00 00 68
        // or similar ISO 14443-3A patterns
        if atrBytes.count >= 4 {
            // Look for ISO 14443 Type A patterns
            if (atrBytes.contains(0x80) && atrBytes.contains(0x01)) ||
               (atrBytes[0] == 0x3B && atrBytes.count > 10) ||
               atrHex.contains("80 4F 0C A0 00 00 03 06") {
                GeneralUtils.log("Detected NTAG213 (ISO 14443-3A)")
                return .ntag213
            }
        }
        
        // Check for MIFARE
        if atrBytes.count > 5 && atrBytes[5] == 0x08 {
            GeneralUtils.log("Detected MIFARE")
            return .mifare
        }
        
        // Check for generic ISO 7816
        if atrBytes.count > 0 && (atrBytes[0] == 0x3B || atrBytes[0] == 0x3F) {
            GeneralUtils.log("Detected generic ISO 7816 card")
            return .iso7816Generic
        }
        
        GeneralUtils.log("Unknown card type")
        return .unknown
    }
    
    // MARK: - Main NDEF Extraction
    
    private func extractNDEFData(from terminal: CardTerminal) {
        do {
            let card = try terminal.connect(protocolString: "*")
            let channel = try card.basicChannel()
            
            // Get ATR (Answer To Reset) to identify card type
            let atr = card.atr
            GeneralUtils.log("Card ATR: \(atr.bytes.map { String(format: "%02X", $0) }.joined(separator: " "))")
            
            // Identify card type
            let cardType = identifyCardType(atr: atr)
            
            // Try to get card UID
            do {
                let getUID = try CommandAPDU(cla: 0xFF, ins: 0xCA, p1: 0x00, p2: 0x00, ne: 0)
                let uidResponse = try channel.transmit(apdu: getUID)
                if uidResponse.sw == 0x9000 {
                    GeneralUtils.log("Card UID: \(uidResponse.data.map { String(format: "%02X", $0) }.joined(separator: " "))")
                }
            } catch {
                GeneralUtils.log("Could not read UID")
            }
            
            // Try different extraction methods based on card type
            var ndefData: [UInt8]?
            
            switch cardType {
            case .fujitsuISO7816:
                ndefData = tryFujitsuISO7816Read(channel: channel)
            case .ntag213, .mifare:
                ndefData = tryExtractNDEF(from: channel, atr: atr)
            case .iso7816Generic:
                ndefData = tryGenericISO7816Read(channel: channel) ?? tryExtractNDEF(from: channel, atr: atr)
            case .unknown:
                ndefData = tryExtractNDEF(from: channel, atr: atr)
            }
            
            if let ndefData = ndefData {
                GeneralUtils.log("NDEF data extracted successfully")
                GeneralUtils.log("Raw NDEF: \(ndefData.map { String(format: "%02X", $0) }.joined(separator: " "))")
                
                // Process NDEF data using scene delegate GeneralUtils.logic
                handleExtractedNDEF(ndefData)
                
                delegate?.cardStateMonitor(self, didExtractNDEFData: ndefData, from: terminal)
            } else {
                GeneralUtils.log("Could not extract NDEF data from this card")
            }
            
            try card.disconnect(reset: false)
        } catch {
            GeneralUtils.log("NDEF extraction failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Fujitsu ISO 7816 Specific Methods
    
    /// Extract NDEF data from Fujitsu ISO 7816 smartcards
    private func tryFujitsuISO7816Read(channel: CardChannel) -> [UInt8]? {
        GeneralUtils.log("=== Fujitsu ISO 7816 Read Method ===")
        
        // Method 1: Try selecting NDEF application using standard AID
        if let data = trySelectNDEFApplication(channel: channel) {
            return data
        }
        
        // Method 2: Try Fujitsu-specific file selection
        if let data = tryFujitsuFileSelection(channel: channel) {
            return data
        }
        
        // Method 3: Try reading from master file
        if let data = tryFujitsuMasterFileRead(channel: channel) {
            return data
        }
        
        // Method 4: Try generic ISO 7816 commands
        if let data = tryGenericISO7816Read(channel: channel) {
            return data
        }
        
        return nil
    }
    
    /// Select NDEF application using standard NFC Forum AID
    private func trySelectNDEFApplication(channel: CardChannel) -> [UInt8]? {
        do {
            GeneralUtils.log("Trying to select NDEF application...")
            
            // NFC Forum NDEF Application AID: D2760000850101
            let ndefAID: [UInt8] = [0xD2, 0x76, 0x00, 0x00, 0x85, 0x01, 0x01]
            let selectAID = try CommandAPDU(cla: 0x00, ins: 0xA4, p1: 0x04, p2: 0x00, data: ndefAID, ne: 256)
            let response = try channel.transmit(apdu: selectAID)
            
            GeneralUtils.log("Select NDEF AID response: \(String(format: "%04X", response.sw))")
            
            if response.sw == 0x9000 {
                GeneralUtils.log("NDEF application selected successfully")
                
                // Try to select and read NDEF file
                return tryReadNDEFFile(channel: channel)
            } else if response.sw == 0x6A82 {
                GeneralUtils.log("NDEF application not found")
            }
        } catch {
            GeneralUtils.log("Error selecting NDEF application: \(error.localizedDescription)")
        }
        return nil
    }
    
    /// Read NDEF file after application selection
    private func tryReadNDEFFile(channel: CardChannel) -> [UInt8]? {
        do {
            // Common NDEF file IDs
            let ndefFileIDs: [[UInt8]] = [
                [0xE1, 0x04], // Standard NDEF file ID
                [0x00, 0x01], // Alternative file ID
                [0x00, 0x02]  // Another alternative
            ]
            
            for fileID in ndefFileIDs {
                GeneralUtils.log("Trying to select file: \(fileID.map { String(format: "%02X", $0) }.joined())")
                
                // Select file
                let selectFile = try CommandAPDU(cla: 0x00, ins: 0xA4, p1: 0x00, p2: 0x00, data: fileID, ne: 256)
                let selectResponse = try channel.transmit(apdu: selectFile)
                
                if selectResponse.sw == 0x9000 {
                    GeneralUtils.log("File selected successfully")
                    
                    // Read binary data
                    var allData: [UInt8] = []
                    var offset: UInt16 = 0
                    var readMore = true
                    
                    while readMore && offset < 4096 {
                        let p1 = UInt8((offset >> 8) & 0xFF)
                        let p2 = UInt8(offset & 0xFF)
                        
                        let readBinary = try CommandAPDU(cla: 0x00, ins: 0xB0, p1: p1, p2: p2, ne: 256)
                        let readResponse = try channel.transmit(apdu: readBinary)
                        
                        if readResponse.sw == 0x9000 {
                            if readResponse.data.isEmpty {
                                break
                            }
                            allData.append(contentsOf: readResponse.data)
                            offset += UInt16(readResponse.data.count)
                            
                            GeneralUtils.log("Read \(readResponse.data.count) bytes at offset \(offset - UInt16(readResponse.data.count))")
                        } else if readResponse.sw == 0x6282 {
                            // End of file
                            GeneralUtils.log("End of file reached")
                            break
                        } else {
                            readMore = false
                        }
                    }
                    
                    if !allData.isEmpty {
                        GeneralUtils.log("Total data read: \(allData.count) bytes")
                        if let ndefMessage = extractNDEFFromRawData(allData) {
                            return ndefMessage
                        }
                        return allData
                    }
                }
            }
        } catch {
            GeneralUtils.log("Error reading NDEF file: \(error.localizedDescription)")
        }
        return nil
    }
    
    /// Try Fujitsu-specific file selection methods
    private func tryFujitsuFileSelection(channel: CardChannel) -> [UInt8]? {
        do {
            GeneralUtils.log("Trying Fujitsu-specific file selection...")
            
            // Select Master File (MF)
            let selectMF = try CommandAPDU(cla: 0x00, ins: 0xA4, p1: 0x00, p2: 0x00, data: [0x3F, 0x00], ne: 256)
            let mfResponse = try channel.transmit(apdu: selectMF)
            
            if mfResponse.sw == 0x9000 {
                GeneralUtils.log("Master file selected")
                
                // Try to select common Fujitsu dedicated files
                let fujitsuFileIDs: [[UInt8]] = [
                    [0x00, 0x01], // Common data file
                    [0x00, 0x02], // Alternative data file
                    [0xE1, 0x03], // NDEF container
                    [0xE1, 0x04]  // NDEF data file
                ]
                
                for fileID in fujitsuFileIDs {
                    let selectDF = try CommandAPDU(cla: 0x00, ins: 0xA4, p1: 0x02, p2: 0x00, data: fileID, ne: 256)
                    let dfResponse = try channel.transmit(apdu: selectDF)
                    
                    if dfResponse.sw == 0x9000 {
                        GeneralUtils.log("Selected Fujitsu file: \(fileID.map { String(format: "%02X", $0) }.joined())")
                        
                        if let data = tryReadBinaryData(channel: channel, maxBytes: 2048) {
                            if let ndefMessage = extractNDEFFromRawData(data) {
                                return ndefMessage
                            }
                        }
                    }
                }
            }
        } catch {
            GeneralUtils.log("Error in Fujitsu file selection: \(error.localizedDescription)")
        }
        return nil
    }
    
    /// Try reading from Fujitsu master file structure
    private func tryFujitsuMasterFileRead(channel: CardChannel) -> [UInt8]? {
        do {
            GeneralUtils.log("Trying Fujitsu master file read...")
            
            // Some Fujitsu cards allow direct read without explicit selection
            if let data = tryReadBinaryData(channel: channel, maxBytes: 2048) {
                GeneralUtils.log("Successfully read \(data.count) bytes from master file")
                if let ndefMessage = extractNDEFFromRawData(data) {
                    return ndefMessage
                }
                return data
            }
        } catch {
            GeneralUtils.log("Error reading Fujitsu master file: \(error.localizedDescription)")
        }
        return nil
    }
    
    /// Generic ISO 7816 read method
    private func tryGenericISO7816Read(channel: CardChannel) -> [UInt8]? {
        do {
            GeneralUtils.log("Trying generic ISO 7816 read...")
            
            // Try reading records
            for recordNumber in 1...20 {
                let readRecord = try CommandAPDU(cla: 0x00, ins: 0xB2, p1: UInt8(recordNumber), p2: 0x04, ne: 256)
                let response = try channel.transmit(apdu: readRecord)
                
                if response.sw == 0x9000 && !response.data.isEmpty {
                    GeneralUtils.log("Read record \(recordNumber): \(response.data.count) bytes")
                    if let ndefMessage = extractNDEFFromRawData(response.data) {
                        return ndefMessage
                    }
                } else if response.sw != 0x6A83 { // Not "record not found"
                    break
                }
            }
            
            // Try binary read at different offsets
            if let data = tryReadBinaryData(channel: channel, maxBytes: 2048) {
                if let ndefMessage = extractNDEFFromRawData(data) {
                    return ndefMessage
                }
                return data
            }
        } catch {
            GeneralUtils.log("Error in generic ISO 7816 read: \(error.localizedDescription)")
        }
        return nil
    }
    
    /// Helper method to read binary data from card
    private func tryReadBinaryData(channel: CardChannel, maxBytes: Int) -> [UInt8]? {
        do {
            var allData: [UInt8] = []
            var offset: UInt16 = 0
            
            while offset < maxBytes {
                let p1 = UInt8((offset >> 8) & 0xFF)
                let p2 = UInt8(offset & 0xFF)
                let bytesToRead = min(256, maxBytes - Int(offset))
                
                let readBinary = try CommandAPDU(cla: 0x00, ins: 0xB0, p1: p1, p2: p2, ne: bytesToRead)
                let response = try channel.transmit(apdu: readBinary)
                
                if response.sw == 0x9000 {
                    if response.data.isEmpty {
                        break
                    }
                    allData.append(contentsOf: response.data)
                    offset += UInt16(response.data.count)
                    
                    // Stop if we read less than requested
                    if response.data.count < bytesToRead {
                        break
                    }
                } else if response.sw == 0x6B00 {
                    // Wrong P1/P2 - try different offset
                    break
                } else {
                    break
                }
            }
            
            return allData.isEmpty ? nil : allData
        } catch {
            GeneralUtils.log("Error reading binary data: \(error.localizedDescription)")
        }
        return nil
    }

    // Process NDEF data using scene delegate GeneralUtils.logic
    private func handleExtractedNDEF(_ ndefData: [UInt8]) {
        GeneralUtils.log("Starting NFC scan handling...")

        // Convert to raw hex string
        let rawData = Data(ndefData)
        let rawHex = rawData.map { String(format: "%02hhx", $0) }.joined()
        GeneralUtils.log("Raw NDEF Data (Hex): \(rawHex)")

        // Trim leading null bytes (optional)
        let trimmed = rawData.drop { $0 == 0x00 }
        let trimmedHex = trimmed.map { String(format: "%02hhx", $0) }.joined()
        GeneralUtils.log("Trimmed Data (Hex): \(trimmedHex)")

        // Try decode as UTF-8 text
        if let text = String(data: trimmed, encoding: .utf8) {
            GeneralUtils.log("Decoded UTF-8 Text: \(text)")
        } else {
            GeneralUtils.log("Unable to decode trimmed data as UTF-8 text.")
        }

        // Just print — no further processing
        GeneralUtils.log("NFC scan handling done.")
    }

    private func tryExtractNDEF(from channel: CardChannel, atr: ATR) -> [UInt8]? {
        GeneralUtils.log("=== Starting NDEF Extraction ===")
        
        // Method 1: Try Type 4 Tag (ISO-DEP) commands first
        if let data = tryType4TagRead(channel: channel) {
            GeneralUtils.log("Successfully extracted via Type 4 Tag method")
            return data
        }
        
        // Method 2: Try MIFARE commands
        if let data = tryMIFARERead(channel: channel) {
            GeneralUtils.log("Successfully extracted via MIFARE method")
            return data
        }
        
        // Method 3: Try PC/SC specific commands
        if let data = tryPCSCRead(channel: channel) {
            GeneralUtils.log("Successfully extracted via PC/SC method")
            return data
        }
        
        GeneralUtils.log("All NDEF extraction methods failed")
        return nil
    }
    
    // Method 1: Type 4 Tag (ISO-DEP) Commands
    private func tryType4TagRead(channel: CardChannel) -> [UInt8]? {
        do {
            GeneralUtils.log("Trying Type 4 Tag commands...")
            
            // Select NDEF Tag Application
            let selectNDEF: [UInt8] = [0xD2, 0x76, 0x00, 0x00, 0x85, 0x01, 0x01]
            let selectAPDU = try CommandAPDU(cla: 0x00, ins: 0xA4, p1: 0x04, p2: 0x00, data: selectNDEF, ne: 256)
            let selectResponse = try channel.transmit(apdu: selectAPDU)
            
            GeneralUtils.log("Select NDEF response: \(String(format: "%04X", selectResponse.sw))")
            
            if selectResponse.sw == 0x9000 {
                // Select Capability Container file
                let selectCC = try CommandAPDU(cla: 0x00, ins: 0xA4, p1: 0x00, p2: 0x0C, data: [0xE1, 0x03], ne: 256)
                let ccResponse = try channel.transmit(apdu: selectCC)
                
                if ccResponse.sw == 0x9000 {
                    // Read CC
                    let readCC = try CommandAPDU(cla: 0x00, ins: 0xB0, p1: 0x00, p2: 0x00, ne: 15)
                    let ccData = try channel.transmit(apdu: readCC)
                    
                    if ccData.sw == 0x9000 {
                        GeneralUtils.log("CC Data: \(ccData.data.map { String(format: "%02X", $0) }.joined(separator: " "))")
                        
                        // Select NDEF file
                        let selectNDEFFile = try CommandAPDU(cla: 0x00, ins: 0xA4, p1: 0x00, p2: 0x0C, data: [0xE1, 0x04], ne: 256)
                        let ndefFileResponse = try channel.transmit(apdu: selectNDEFFile)
                        
                        if ndefFileResponse.sw == 0x9000 {
                            // Read NDEF data length
                            let readLength = try CommandAPDU(cla: 0x00, ins: 0xB0, p1: 0x00, p2: 0x00, ne: 2)
                            let lengthResponse = try channel.transmit(apdu: readLength)
                            
                            if lengthResponse.sw == 0x9000 && lengthResponse.data.count >= 2 {
                                let ndefLength = Int(lengthResponse.data[0]) << 8 | Int(lengthResponse.data[1])
                                GeneralUtils.log("NDEF Length: \(ndefLength)")
                                
                                if ndefLength > 0 && ndefLength < 2048 {
                                    // Read NDEF message
                                    let readNDEF = try CommandAPDU(cla: 0x00, ins: 0xB0, p1: 0x00, p2: 0x02, ne: ndefLength)
                                    let ndefResponse = try channel.transmit(apdu: readNDEF)
                                    
                                    if ndefResponse.sw == 0x9000 {
                                        GeneralUtils.log("Type 4 NDEF read: \(ndefResponse.data.count) bytes")
                                        return ndefResponse.data
                                    }
                                }
                            }
                        }
                    }
                }
            }
            
        } catch let error {
            GeneralUtils.log("Type 4 Tag read error: \(error.localizedDescription)")
        }
        return nil
    }
    
    // Method 2: MIFARE Commands - Enhanced for NTAG213
    private func tryMIFARERead(channel: CardChannel) -> [UInt8]? {
        do {
            GeneralUtils.log("Trying NTAG213/MIFARE read...")
            
            // NTAG213 memory structure:
            // Pages 0-3: UID, BCC, Internal, Lock bytes
            // Page 4: Capability Container (CC)
            // Pages 5+: NDEF message
            // Pages 40-44: Configuration pages
            
            var allData: [UInt8] = []
            
            // First, try reading page by page (NTAG213 method)
            GeneralUtils.log("Trying page-by-page read (NTAG213 method)...")
            
            for page in 4..<40 { // NTAG213 has 45 pages total, read data pages
                let readPage = try CommandAPDU(cla: 0xFF, ins: 0xB0, p1: 0x00, p2: UInt8(page), ne: 4)
                let response = try channel.transmit(apdu: readPage)
                
                if page == 4 {
                    GeneralUtils.log("Read page \(page) (CC) - SW: \(String(format: "%04X", response.sw))")
                    if response.sw == 0x9000 {
                        GeneralUtils.log("CC data: \(response.data.map { String(format: "%02X", $0) }.joined(separator: " "))")
                    }
                }
                
                if response.sw == 0x9000 {
                    allData.append(contentsOf: response.data)
                    
                    // Stop if we hit the end marker (0xFE)
                    if response.data.contains(0xFE) {
                        GeneralUtils.log("Found NDEF end marker at page \(page)")
                        break
                    }
                } else {
                    GeneralUtils.log("Failed to read page \(page): \(String(format: "%04X", response.sw))")
                    break
                }
            }
            
            if !allData.isEmpty {
                GeneralUtils.log("NTAG213 page read: \(allData.count) bytes")
                if let ndefMessage = extractNDEFFromRawData(allData) {
                    return ndefMessage
                }
            }
            
            // Fallback: Try block reading (16 bytes at a time)
            GeneralUtils.log("Trying block read method...")
            allData.removeAll()
            
            for block in 1..<12 {
                let readBlock = try CommandAPDU(cla: 0xFF, ins: 0xB0, p1: 0x00, p2: UInt8(block), ne: 16)
                let response = try channel.transmit(apdu: readBlock)
                
                if block == 1 {
                    GeneralUtils.log("Read block \(block) - SW: \(String(format: "%04X", response.sw))")
                }
                
                if response.sw == 0x9000 {
                    allData.append(contentsOf: response.data)
                } else {
                    break
                }
            }
            
            if !allData.isEmpty {
                GeneralUtils.log("MIFARE block read: \(allData.count) bytes")
                if let ndefMessage = extractNDEFFromRawData(allData) {
                    return ndefMessage
                }
                return allData
            }
            
        } catch let error {
            GeneralUtils.log("MIFARE read error: \(error.localizedDescription)")
        }
        return nil
    }
    
    // Method 3: PC/SC Specific Commands
    private func tryPCSCRead(channel: CardChannel) -> [UInt8]? {
        do {
            GeneralUtils.log("Trying PC/SC specific commands...")
            
            // Try binary read with different offsets
            let offsets: [UInt16] = [0x0000, 0x0004, 0x0010, 0x0014]
            
            for offset in offsets {
                let p1 = UInt8((offset >> 8) & 0xFF)
                let p2 = UInt8(offset & 0xFF)
                
                let readBinary = try CommandAPDU(cla: 0xFF, ins: 0xB0, p1: p1, p2: p2, ne: 128)
                let response = try channel.transmit(apdu: readBinary)
                
                GeneralUtils.log("Read binary offset \(String(format: "%04X", offset)) - SW: \(String(format: "%04X", response.sw))")
                
                if response.sw == 0x9000 && !response.data.isEmpty {
                    GeneralUtils.log("Data: \(response.data.prefix(32).map { String(format: "%02X", $0) }.joined(separator: " "))")
                    
                    if let ndefMessage = extractNDEFFromRawData(response.data) {
                        return ndefMessage
                    }
                    
                    return response.data
                }
            }
            
        } catch let error {
            GeneralUtils.log("PC/SC read error: \(error.localizedDescription)")
        }
        return nil
    }
    
    // Helper: Extract NDEF message from raw tag data - Enhanced for NTAG213
    private func extractNDEFFromRawData(_ data: [UInt8]) -> [UInt8]? {
        GeneralUtils.log("Extracting NDEF from \(data.count) bytes of raw data")
        GeneralUtils.log("First 32 bytes: \(data.prefix(32).map { String(format: "%02X", $0) }.joined(separator: " "))")
        
        // NTAG213 memory structure:
        // Page 4 (bytes 0-3): Capability Container (CC)
        // - Byte 0: 0xE1 (NDEF Magic Number)
        // - Byte 1: 0x10 (Version 1.0)
        // - Byte 2: Size (0x12 = 18 pages = 72 bytes for NTAG213)
        // - Byte 3: Read/Write access (0x00 = read/write)
        // Page 5+ (bytes 4+): NDEF message with TLV structure
        
        // Method 1: Look for NDEF TLV (Type-Length-Value) structure
        for i in 0..<data.count - 2 {
            // TLV Type 0x03 = NDEF Message
            if data[i] == 0x03 {
                GeneralUtils.log("Found NDEF TLV type at offset \(i)")
                
                let length: Int
                let messageStart: Int
                
                // Handle both short and long length formats
                if i + 1 < data.count {
                    if data[i + 1] == 0xFF {
                        // Long format: 0x03 0xFF [length high] [length low]
                        if i + 3 < data.count {
                            length = (Int(data[i + 2]) << 8) | Int(data[i + 3])
                            messageStart = i + 4
                        } else {
                            continue
                        }
                    } else {
                        // Short format: 0x03 [length]
                        length = Int(data[i + 1])
                        messageStart = i + 2
                    }
                    
                    GeneralUtils.log("NDEF TLV length: \(length), message starts at: \(messageStart)")
                    
                    if length > 0 && length < 1024 && messageStart + length <= data.count {
                        let ndefMessage = Array(data[messageStart..<(messageStart + length)])
                        GeneralUtils.log("Extracted NDEF message (\(ndefMessage.count) bytes): \(ndefMessage.map { String(format: "%02X", $0) }.joined(separator: " "))")
                        return ndefMessage
                    }
                }
            }
        }
        
        // Method 2: Look for NDEF record header directly
        for i in 0..<data.count - 3 {
            let header = data[i]
            // Check for NDEF record header patterns
            if header == 0xD1 || header == 0x91 || header == 0x51 {
                GeneralUtils.log("Found potential NDEF record header \(String(format: "%02X", header)) at offset \(i)")
                
                // Validate it's a proper NDEF record
                if i + 2 < data.count {
                    let typeLength = Int(data[i + 1])
                    let payloadLength = Int(data[i + 2])
                    
                    if typeLength > 0 && payloadLength > 0 && i + 3 + typeLength + payloadLength <= data.count {
                        // Extract the complete record
                        let recordEnd = i + 3 + typeLength + payloadLength
                        let ndefRecord = Array(data[i..<recordEnd])
                        GeneralUtils.log("Found valid NDEF record at offset \(i), length: \(ndefRecord.count)")
                        return ndefRecord
                    }
                }
            }
        }
        
        // Method 3: Look for Capability Container and parse from there
        for i in 0..<data.count - 4 {
            if data[i] == 0xE1 && data[i + 1] == 0x10 {
                GeneralUtils.log("Found Capability Container at offset \(i)")
                GeneralUtils.log("CC: \(data[i..<min(i+4, data.count)].map { String(format: "%02X", $0) }.joined(separator: " "))")
                
                // NDEF data starts after CC (4 bytes)
                let ndefStart = i + 4
                if ndefStart < data.count {
                    let remainingData = Array(data[ndefStart...])
                    GeneralUtils.log("Recursively parsing remaining data from offset \(ndefStart)")
                    if let ndef = extractNDEFFromRawData(remainingData) {
                        return ndef
                    }
                }
            }
        }
        
        // Method 4: Skip null bytes and look for NDEF content
        var cleanData: [UInt8] = []
        var foundNonZero = false
        
        for byte in data {
            if byte != 0x00 {
                foundNonZero = true
            }
            if foundNonZero {
                cleanData.append(byte)
            }
        }
        
        if cleanData.count != data.count && cleanData.count > 4 {
            GeneralUtils.log("Trying with cleaned data (\(cleanData.count) bytes)")
            return extractNDEFFromRawData(cleanData)
        }
        
        GeneralUtils.log("No NDEF message found in raw data")
        return nil
    }
    
    // Helper: Parse URL from NDEF data - Enhanced for NTAG213
    private func parseNDEFUrl(from data: [UInt8]) -> String? {
        let prefixes = [
            "", "http://www.", "https://www.", "http://", "https://",
        ]
        
        GeneralUtils.log("Parsing NDEF URL from \(data.count) bytes")
        GeneralUtils.log("Raw data: \(data.map { String(format: "%02X", $0) }.joined(separator: " "))")
        
        // Method 1: Look for NDEF record with proper header
        var index = 0
        while index <= data.count - 4 {
            let header = data[index]
            
            // Check for NDEF record header patterns
            // 0xD1 = MB=1, ME=1, CF=0, SR=1, IL=0, TNF=1 (Well-known type)
            // 0x91 = MB=1, ME=0, CF=0, SR=1, IL=0, TNF=1
            // 0x51 = MB=0, ME=1, CF=0, SR=1, IL=0, TNF=1
            if header == 0xD1 || header == 0x91 || header == 0x51 {
                GeneralUtils.log("Found NDEF header \(String(format: "%02X", header)) at index \(index)")
                
                if index + 2 < data.count {
                    let typeLength = Int(data[index + 1])
                    let payloadLength = Int(data[index + 2])
                    
                    GeneralUtils.log("Type length: \(typeLength), Payload length: \(payloadLength)")
                    
                    if typeLength == 1 && payloadLength > 1 && index + 3 + typeLength + payloadLength <= data.count {
                        let type = data[index + 3]
                        
                        GeneralUtils.log("Record type: \(String(format: "%02X", type)) (\(Character(UnicodeScalar(type) ?? UnicodeScalar(63)!)))")
                        
                        if type == 0x55 { // 'U' for URI
                            let payloadStart = index + 3 + typeLength
                            let uriIdentifier = data[payloadStart]
                            let uriStart = payloadStart + 1
                            let uriEnd = payloadStart + payloadLength
                            
                            GeneralUtils.log("URI identifier: \(uriIdentifier)")
                            
                            if uriStart < uriEnd && uriEnd <= data.count {
                                let uriBytes = Array(data[uriStart..<uriEnd])
                                
                                GeneralUtils.log("URI bytes: \(uriBytes.map { String(format: "%02X", $0) }.joined(separator: " "))")
                                
                                // Clean the URI bytes - stop at first null or invalid character
                                var cleanBytes: [UInt8] = []
                                for byte in uriBytes {
                                    if byte == 0x00 || byte == 0xFE || byte == 0xFF {
                                        break
                                    }
                                    if byte >= 32 && byte <= 126 {
                                        cleanBytes.append(byte)
                                    }
                                }
                                
                                if !cleanBytes.isEmpty, let uriString = String(bytes: cleanBytes, encoding: .utf8) {
                                    let prefix = Int(uriIdentifier) < prefixes.count ? prefixes[Int(uriIdentifier)] : ""
                                    let fullUrl = prefix + uriString
                                    
                                    GeneralUtils.log("Successfully parsed URL: \(fullUrl)")
                                    return fullUrl
                                }
                            }
                        }
                    }
                }
            }
            index += 1
        }
        
        // Method 2: Look for URI pattern without proper NDEF header (fallback)
        GeneralUtils.log("Method 1 failed, trying fallback method...")
        
        for i in 0..<data.count - 1 {
            let byte = data[i]
            
            // Look for URI identifier byte followed by readable text
            if byte < prefixes.count {
                let remainingBytes = Array(data[(i + 1)...])
                var cleanBytes: [UInt8] = []
                
                for b in remainingBytes {
                    if b == 0x00 || b == 0xFE || b == 0xFF {
                        break
                    }
                    if b >= 32 && b <= 126 {
                        cleanBytes.append(b)
                    } else {
                        break
                    }
                }
                
                if cleanBytes.count > 3, let uriString = String(bytes: cleanBytes, encoding: .utf8) {
                    // Check if it looks like a URL
                    if uriString.contains(".") && (uriString.contains("com") || uriString.contains("org") || uriString.contains("net") || uriString.contains("io")) {
                        let prefix = prefixes[Int(byte)]
                        let fullUrl = prefix + uriString
                        
                        GeneralUtils.log("Found URL via fallback method: \(fullUrl)")
                        return fullUrl
                    }
                }
            }
        }
        
        // Method 3: Look for plain text URLs
        GeneralUtils.log("Trying to find plain text URL...")
        
        if let dataString = String(data: Data(data), encoding: .utf8) {
            let patterns = ["http://", "https://", "www."]
            for pattern in patterns {
                if let range = dataString.range(of: pattern) {
                    let urlStart = dataString[range.lowerBound...]
                    if let spaceRange = urlStart.range(of: " ") {
                        let url = String(urlStart[..<spaceRange.lowerBound])
                        GeneralUtils.log("Found plain text URL: \(url)")
                        return url
                    } else {
                        let url = String(urlStart).trimmingCharacters(in: .whitespacesAndNewlines)
                        if url.count > pattern.count {
                            GeneralUtils.log("Found plain text URL: \(url)")
                            return url
                        }
                    }
                }
            }
        }
        
       GeneralUtils.log("No URL found in NDEF data")
        return nil
    }
}

/// The `CardStateMonitorDelegate` protocol defines the methods that a delegate
/// of a `CardStateMonitor` object must adopt.
protocol CardStateMonitorDelegate {

    /// Invoked when the card is inserted or removed.
    ///
    /// - Parameters:
    ///   - monitor: the card state monitor
    ///   - terminal: the card terminal
    ///   - prevState: the previous state
    ///   - currState: the current state
    func cardStateMonitor(_ monitor: CardStateMonitor,
                          didChangeState terminal: CardTerminal,
                          prevState: CardStateMonitor.CardState,
                          currState: CardStateMonitor.CardState)
    
    /// Invoked when NDEF data is extracted from the card.
    ///
    /// - Parameters:
    ///   - monitor: the card state monitor
    ///   - ndefData: the extracted NDEF data
    ///   - terminal: the card terminal
    func cardStateMonitor(_ monitor: CardStateMonitor,
                          didExtractNDEFData ndefData: [UInt8],
                          from terminal: CardTerminal)
}



