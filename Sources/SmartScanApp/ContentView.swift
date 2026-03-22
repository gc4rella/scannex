import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: AppViewModel

    private let previewColumns = [
        GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 16)
    ]

    var body: some View {
        HSplitView {
            scannerSidebar
                .frame(minWidth: 300, idealWidth: 340)

            previewPane
                .frame(minWidth: 420)

            driveSidebar
                .frame(minWidth: 320, idealWidth: 360)
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor), Color(nsColor: .controlBackgroundColor)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .task {
            viewModel.start()
            if viewModel.isDriveConnected {
                await viewModel.refreshFolders()
            }
        }
        .onDisappear {
            viewModel.stop()
        }
        .onChange(of: viewModel.selectedDeviceID) { _, _ in
            viewModel.alignOptionsToSelectedDevice()
        }
        .alert("Smart Scan", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - Scanner Sidebar

    private var scannerSidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Device & Scan", systemImage: "scanner")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Device", selection: Binding(
                        get: { viewModel.selectedDeviceID ?? "" },
                        set: { viewModel.selectedDeviceID = $0.isEmpty ? nil : $0 }
                    )) {
                        if viewModel.devices.isEmpty {
                            Text("No scanners found").tag("")
                        } else {
                            ForEach(viewModel.devices) { device in
                                Text(device.name).tag(device.id)
                            }
                        }
                    }
                    .pickerStyle(.menu)

                    if let selectedDevice = viewModel.selectedDevice {
                        HStack(spacing: 12) {
                            capabilityBadge("ADF", available: selectedDevice.supportsAdf, icon: "tray.full.fill")
                            capabilityBadge("Flatbed", available: selectedDevice.supportsFlatbed, icon: "doc.viewfinder.fill")
                            capabilityBadge("Duplex", available: selectedDevice.supportsDuplex, icon: "doc.on.doc.fill")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("Scanner", systemImage: "printer")
                    .font(.headline)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Source", selection: $viewModel.scanOptions.source) {
                        if viewModel.selectedDevice?.supportsAdf == true {
                            Text("ADF").tag(ScanSource.adf)
                        }
                        if viewModel.selectedDevice?.supportsFlatbed == true {
                            Text("Flatbed").tag(ScanSource.flatbed)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Color", selection: $viewModel.scanOptions.colorMode) {
                        ForEach(viewModel.selectedDevice?.colorModes ?? ScanColorMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Picker("Resolution", selection: $viewModel.scanOptions.resolutionDpi) {
                        ForEach(viewModel.selectedDevice?.resolutions ?? [150, 300, 600], id: \.self) { dpi in
                            Text("\(dpi) DPI").tag(dpi)
                        }
                    }

                    Picker("Page Size", selection: Binding(
                        get: { viewModel.scanOptions.pageSize?.id ?? "" },
                        set: { selectedID in
                            viewModel.scanOptions.pageSize = selectedID.isEmpty ? nil : viewModel.selectedDevice?.pageSizes.first(where: { $0.id == selectedID })
                        }
                    )) {
                        Text("Auto").tag("")
                        ForEach(viewModel.selectedDevice?.pageSizes ?? []) { pageSize in
                            Text(pageSize.title).tag(pageSize.id)
                        }
                    }

                    Toggle("Duplex", isOn: $viewModel.scanOptions.duplex)
                        .disabled(!(viewModel.selectedDevice?.supportsDuplex ?? false))

                    Picker("Save Format", selection: $viewModel.scanOptions.outputFormat) {
                        ForEach(ExportFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("Scan Options", systemImage: "slider.horizontal.3")
                    .font(.headline)
            }

            if viewModel.isScanning {
                Button(role: .destructive) {
                    viewModel.cancelScan()
                } label: {
                    HStack {
                        ProgressView()
                            .controlSize(.small)
                        Text("Cancel Scan")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
            } else {
                Button {
                    viewModel.performScan()
                } label: {
                    HStack {
                        Image(systemName: "scanner.fill")
                        Text("Scan Document")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentColor)
                .controlSize(.large)
                .disabled(viewModel.selectedDeviceID == nil || viewModel.isUploading)
            }

            Text(viewModel.statusMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Text("Log: \(viewModel.logPath)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(2)

            Spacer()
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Preview Pane

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Preview", systemImage: "eye")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Spacer()
                if let currentScanJob = viewModel.currentScanJob {
                    Text("\(currentScanJob.pages.count) page\(currentScanJob.pages.count == 1 ? "" : "s")")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.quaternary, in: Capsule())
                }
                Button(role: .destructive) {
                    viewModel.clearScan()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .disabled(viewModel.currentScanJob == nil)
            }

            GroupBox {
                if let currentScanJob = viewModel.currentScanJob, !currentScanJob.pages.isEmpty {
                    ScrollView {
                        LazyVGrid(columns: previewColumns, spacing: 16) {
                            ForEach(currentScanJob.pages) { page in
                                VStack(alignment: .leading, spacing: 8) {
                                    Image(nsImage: page.previewImage)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(maxWidth: .infinity)
                                        .background(Color.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .shadow(color: .black.opacity(0.1), radius: 8, y: 3)

                                    Text("Page \(page.index)")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                        .padding()
                    }
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "doc.viewfinder")
                            .font(.system(size: 44))
                            .foregroundStyle(.tertiary)
                        Text("Scan a document to preview pages here.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Save Sidebar

    private var driveSidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Save", systemImage: "square.and.arrow.down")
                .font(.system(size: 22, weight: .bold, design: .rounded))

            // MARK: Save to Folder

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        if let folder = viewModel.selectedLocalFolder {
                            Image(systemName: "folder.fill")
                                .foregroundColor(.accentColor)
                            Text(folder.lastPathComponent)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("No folder selected")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            viewModel.pickLocalFolder()
                        } label: {
                            Label(viewModel.selectedLocalFolder == nil ? "Choose" : "Change", systemImage: "folder.badge.plus")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button {
                        viewModel.saveToLocalFolder()
                    } label: {
                        HStack {
                            Image(systemName: "arrow.down.doc.fill")
                            Text("Save to Folder")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.accentColor)
                    .controlSize(.large)
                    .disabled(viewModel.currentScanJob == nil || viewModel.selectedLocalFolder == nil || viewModel.isScanning)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("Local Folder", systemImage: "folder")
                    .font(.headline)
            }

            if let exportResult = viewModel.exportResult {
                Text("Prepared \(exportResult.fileURLs.count) \(exportResult.format == .pdf ? "PDF" : "PNG") file\(exportResult.fileURLs.count == 1 ? "" : "s").")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Divider()

            // MARK: Google Drive

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Google OAuth Client ID", text: $viewModel.googleClientID)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.caption, design: .monospaced))

                    if viewModel.googleClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Requires a Client ID from Google Cloud Console (APIs & Services > Credentials > Desktop OAuth Client).")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(viewModel.isDriveConnected ? .green : .red.opacity(0.6))
                                .frame(width: 8, height: 8)
                            Text(viewModel.isDriveConnected ? "Connected" : "Not connected")
                                .font(.subheadline.weight(.medium))
                        }

                        Button {
                            Task { await viewModel.connectDrive() }
                        } label: {
                            if viewModel.isAuthenticating {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Label(viewModel.isDriveConnected ? "Reconnect" : "Connect Google Drive", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        .buttonStyle(.bordered)

                        if viewModel.isDriveConnected {
                            HStack {
                                TextField("Search folders", text: $viewModel.folderSearchQuery)
                                    .textFieldStyle(.roundedBorder)
                                Button {
                                    Task { await viewModel.refreshFolders() }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(.borderless)
                            }

                            List(selection: Binding(
                                get: { viewModel.selectedDriveFolder?.id },
                                set: { selectedID in
                                    viewModel.selectedDriveFolder = viewModel.driveFolders.first(where: { $0.id == selectedID })
                                }
                            )) {
                                ForEach(viewModel.driveFolders) { folder in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(folder.name)
                                            .font(.headline)
                                        Text(folder.pathHint)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .tag(folder.id)
                                }
                            }
                            .frame(minHeight: 160)

                            if viewModel.isUploading {
                                Button(role: .destructive) {
                                    viewModel.cancelUpload()
                                } label: {
                                    HStack {
                                        ProgressView()
                                            .controlSize(.small)
                                        Text("Cancel Upload")
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.red)
                                .controlSize(.large)
                            } else {
                                Button {
                                    viewModel.exportAndUpload()
                                } label: {
                                    HStack {
                                        Image(systemName: "arrow.up.doc.fill")
                                        Text("Upload to Google Drive")
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.blue)
                                .controlSize(.large)
                                .disabled(viewModel.currentScanJob == nil || viewModel.selectedDriveFolder == nil || viewModel.isScanning)
                            }
                        }
                    }
                }
                .padding(.top, 8)
            } label: {
                Label("Google Drive", systemImage: "icloud.and.arrow.up")
                    .font(.headline)
            }

            Spacer()
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Helpers

    private func capabilityBadge(_ label: String, available: Bool, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: available ? icon : "xmark.circle")
                .font(.caption2)
            Text(label)
                .font(.caption2)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(available ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08), in: Capsule())
        .foregroundStyle(available ? .primary : .secondary)
    }
}
