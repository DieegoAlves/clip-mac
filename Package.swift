// swift-tools-version: 6.0
import PackageDescription

// Sem Xcode, só com Command Line Tools: XCTest não existe e o swift-testing precisa que o plugin
// de macros e o framework (que moram nas CLT) sejam apontados à mão. Em máquina com Xcode os
// caminhos não existem e as flags são inofensivas. Ver docs/DECISIONS.md (D-01).
let cltDeveloper = "/Library/Developer/CommandLineTools"
let testSwiftSettings: [SwiftSetting] = [
    .unsafeFlags([
        "-plugin-path", "\(cltDeveloper)/usr/lib/swift/host/plugins/testing",
        "-F", "\(cltDeveloper)/Library/Developer/Frameworks",
    ])
]
let testLinkerSettings: [LinkerSetting] = [
    .unsafeFlags([
        "-F", "\(cltDeveloper)/Library/Developer/Frameworks",
        "-Xlinker", "-rpath", "-Xlinker", "\(cltDeveloper)/Library/Developer/Frameworks",
    ])
]

let package = Package(
    name: "Clip",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Clip", targets: ["Clip"]),
        .library(name: "ClipCore", targets: ["ClipCore"]),
        .library(name: "ClipStorage", targets: ["ClipStorage"]),
        .library(name: "ClipCapture", targets: ["ClipCapture"]),
        .library(name: "ClipScreenshot", targets: ["ClipScreenshot"]),
        .library(name: "ClipPaste", targets: ["ClipPaste"]),
        .library(name: "ClipUI", targets: ["ClipUI"]),
        .executable(name: "clip-seed", targets: ["ClipSeed"]),
        .executable(name: "clip-editor-live", targets: ["ClipEditorLive"]),
    ],
    targets: [
        // Domínio puro: modelos, detecção de kind, hash, regras de privacidade (sem UI, sem I/O).
        .target(name: "ClipCore"),
        // SQLite (lib do sistema) + FTS5 + BlobStore em disco.
        .target(name: "ClipStorage", dependencies: ["ClipCore"]),
        // Monitor do NSPasteboard, leitura de snapshots, PrivacyFilter, escrita (recolar).
        .target(name: "ClipCapture", dependencies: ["ClipCore", "ClipStorage"]),
        // Colar no app ativo (PasteService + CGEvent), Acessibilidade, atalho global Carbon.
        .target(name: "ClipPaste", dependencies: ["ClipCore", "ClipStorage", "ClipCapture"]),
        // Captura de tela (utilitário `screencapture`), OCR sob demanda (Vision), anotação. Só carrega quando acionado.
        .target(name: "ClipScreenshot", dependencies: ["ClipCore", "ClipStorage", "ClipCapture"]),
        // Painel flutuante não-ativante (NSPanel + SwiftUI), cards virtualizados, thumbnails, Ajustes.
        .target(name: "ClipUI", dependencies: ["ClipCore", "ClipStorage", "ClipCapture", "ClipPaste"]),
        // App de menu bar (LSUIElement).
        .executableTarget(name: "Clip", dependencies: ["ClipCore", "ClipStorage", "ClipCapture", "ClipScreenshot", "ClipPaste", "ClipUI"]),
        // Ferramenta de dev: gera histórico sintético (10k/50k itens) e mede a busca FTS5. Não vai no .app.
        .executableTarget(name: "ClipSeed", dependencies: ["ClipCore", "ClipStorage"]),
        // Ferramenta de dev: abre o overlay de captura de área sozinho, para teste manual/evidência. Não vai no .app.
        .executableTarget(name: "ClipEditorLive", dependencies: ["ClipScreenshot"]),
        .testTarget(name: "ClipCoreTests", dependencies: ["ClipCore"], swiftSettings: testSwiftSettings, linkerSettings: testLinkerSettings),
        .testTarget(name: "ClipStorageTests", dependencies: ["ClipCore", "ClipStorage"], swiftSettings: testSwiftSettings, linkerSettings: testLinkerSettings),
        .testTarget(name: "ClipPasteTests", dependencies: ["ClipCore", "ClipStorage", "ClipCapture", "ClipPaste"], swiftSettings: testSwiftSettings, linkerSettings: testLinkerSettings),
        .testTarget(name: "ClipUITests", dependencies: ["ClipCore", "ClipStorage", "ClipCapture", "ClipPaste", "ClipUI"], swiftSettings: testSwiftSettings, linkerSettings: testLinkerSettings),
        .testTarget(name: "ClipScreenshotTests", dependencies: ["ClipCore", "ClipStorage", "ClipScreenshot"], swiftSettings: testSwiftSettings, linkerSettings: testLinkerSettings),
        .testTarget(name: "ClipCaptureTests", dependencies: ["ClipCore", "ClipStorage", "ClipCapture"], swiftSettings: testSwiftSettings, linkerSettings: testLinkerSettings),
    ]
)
