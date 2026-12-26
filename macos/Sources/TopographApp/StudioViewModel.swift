import AppKit
import Darwin
import Foundation
import TopographCore
import SwiftUI
import UniformTypeIdentifiers

public struct PathBreadcrumbSegment: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let url: URL
    public let isDirectory: Bool
    public let isActiveFile: Bool

    public init(id: String, name: String, url: URL, isDirectory: Bool, isActiveFile: Bool) {
        self.id = id
        self.name = name
        self.url = url
        self.isDirectory = isDirectory
        self.isActiveFile = isActiveFile
    }
}

public struct NavigationHistoryEntry: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let fileURL: URL
    public let canonicalPath: String
    public let displayName: String
    public let fileName: String
    public let sourceElementID: String?
    public let calledElement: String?

    public init(
        id: UUID = UUID(),
        fileURL: URL,
        canonicalPath: String,
        displayName: String,
        fileName: String,
        sourceElementID: String? = nil,
        calledElement: String? = nil
    ) {
        self.id = id
        self.fileURL = fileURL
        self.canonicalPath = canonicalPath
        self.displayName = displayName
        self.fileName = fileName
        self.sourceElementID = sourceElementID
        self.calledElement = calledElement
    }
}

public struct CallActivityNavigationError: Sendable, Equatable {
    public let calledElement: String
    public let sourceElementID: String?
    public let message: String
    public let needsWorkspaceFolder: Bool

    public init(calledElement: String, sourceElementID: String?, message: String, needsWorkspaceFolder: Bool) {
        self.calledElement = calledElement
        self.sourceElementID = sourceElementID
        self.message = message
        self.needsWorkspaceFolder = needsWorkspaceFolder
    }
}

public enum NavigationHistoryBehavior {
    case clear
    case preserve
}

public enum SidebarTab: String, CaseIterable, Identifiable, Sendable {
    case files = "Files"
    case search = "Search"
    case git = "Git"
    case database = "Database"
    case sessions = "Sessions"

    public var id: String { rawValue }
}

public enum PGResultsTab: String, CaseIterable, Identifiable, Sendable {
    case data = "Data"
    case output = "Output"
    case history = "History"

    public var id: String { rawValue }
}

public enum DiagramPlacement: String, CaseIterable, Identifiable, Sendable {
    case beside = "Beside"
    case below = "Below"

    public var id: String { rawValue }
}

public struct OpenEditorItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let url: URL?
    public let title: String
    public let subtitlePath: String?
    public let documentMode: DiagramDocumentMode
    public let isDirty: Bool
    public let isActive: Bool
    public let isPreview: Bool
}

public enum GitHistoryScope: String, CaseIterable, Identifiable, Sendable {
    case activeFile = "File"
    case repository = "Repo"

    public var id: String { rawValue }
}

public struct RecentWorkspaceEntry: Identifiable, Codable, Sendable, Equatable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let lastOpenedAt: Date

    public init(path: String, name: String, lastOpenedAt: Date = Date()) {
        self.path = path
        self.name = name
        self.lastOpenedAt = lastOpenedAt
    }
}

public enum RecentWorkspacesStore {
    public static let defaultsKey = "Topograph.recentWorkspaceFolders"
    public static let maxEntries = 10
    public static let didChangeNotification = Notification.Name("Topograph.recentWorkspacesDidChange")

    public static func load(userDefaults: UserDefaults = .standard) -> [RecentWorkspaceEntry] {
        guard let data = userDefaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([RecentWorkspaceEntry].self, from: data) else {
            return []
        }
        let fm = FileManager.default
        return decoded.filter { entry in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: entry.path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    public static func record(url: URL, userDefaults: UserDefaults = .standard) {
        let standardized = url.standardizedFileURL
        let entry = RecentWorkspaceEntry(
            path: standardized.path,
            name: standardized.lastPathComponent.isEmpty ? standardized.path : standardized.lastPathComponent,
            lastOpenedAt: Date()
        )
        var list = load(userDefaults: userDefaults).filter { $0.path != entry.path }
        list.insert(entry, at: 0)
        if list.count > maxEntries {
            list = Array(list.prefix(maxEntries))
        }
        if let data = try? JSONEncoder().encode(list) {
            userDefaults.set(data, forKey: defaultsKey)
        }
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

    public static func clear(userDefaults: UserDefaults = .standard) {
        userDefaults.removeObject(forKey: defaultsKey)
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }
}

public enum CanvasBackdrop: String, CaseIterable, Identifiable, Sendable {
    case light = "Light"
    case grid = "Grid"
    case dark = "Dark"

    public var id: String { rawValue }
}

@MainActor
public final class EditorTelemetryStore: ObservableObject {
    @Published public var cursorLine: Int = 1
    @Published public var cursorColumn: Int = 1
    @Published public var lineCount: Int = 1

    public init() {}
}

public struct PinnedWorkspaceItem: Identifiable, Sendable, Equatable {
    public var id: String { canonicalPath }
    public let canonicalPath: String
    public let url: URL
    public let isDirectory: Bool

    public init(canonicalPath: String, url: URL, isDirectory: Bool) {
        self.canonicalPath = canonicalPath
        self.url = url
        self.isDirectory = isDirectory
    }
}

public struct QueuedChatPrompt: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let chatID: String
    public var wirePrompt: String
    public var displayText: String
    public var attachedFiles: [String]
    public var imagePaths: [String]
    public var contextBadge: String?
    public var includeActiveFile: Bool

    public init(
        id: UUID = UUID(),
        chatID: String,
        wirePrompt: String,
        displayText: String,
        attachedFiles: [String] = [],
        imagePaths: [String] = [],
        contextBadge: String? = nil,
        includeActiveFile: Bool = true
    ) {
        self.id = id
        self.chatID = chatID
        self.wirePrompt = wirePrompt
        self.displayText = displayText
        self.attachedFiles = attachedFiles
        self.imagePaths = imagePaths
        self.contextBadge = contextBadge
        self.includeActiveFile = includeActiveFile
    }
}

public enum ReviewDateFormatter {
    private static let currentYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d, HH:mm"
        return f
    }()

    private static let fullYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d, yyyy HH:mm"
        return f
    }()

    public static func format(_ timestamp: Double) -> String {
        guard timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: timestamp)
        let cal = Calendar.current
        if cal.component(.year, from: date) == cal.component(.year, from: Date()) {
            return currentYearFormatter.string(from: date)
        }
        return fullYearFormatter.string(from: date)
    }
}

public enum RebaseWizardStep: Equatable, Sendable {
    case preflight
    case conflicts
    case complete(String)
}

public struct MarkdownScrollTarget: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case heading(index: Int, title: String)
        case embeddedDiagram(index: Int)
        case commentQuote(anchor: String, threadID: String)
    }

    public let kind: Kind
    public let nonce: UUID

    public init(kind: Kind, nonce: UUID = UUID()) {
        self.kind = kind
        self.nonce = nonce
    }
}

@MainActor
public final class StudioViewModel: ObservableObject {
    @Published public var sourceCode: String
    @Published public var params: DiagramParameters
    @Published public var currentFileURL: URL?
    @Published public var isDirty: Bool = false
    @Published public private(set) var documentMode: DiagramDocumentMode = .plantUML
    @Published public private(set) var bpmnCanvasXML: String = ""
    @Published public private(set) var bpmnImportRevision: UInt64 = 0
    @Published public var isBPMNSimulationActive: Bool = false
    @Published public var bpmnSimulationToggleNonce: UUID = UUID()
    @Published public var bpmnSimulationResetNonce: UUID = UUID()
    @Published public private(set) var whiteboardCanvasXML: String = ""
    @Published public private(set) var whiteboardImportRevision: UInt64 = 0
    @Published public var whiteboardElementCount: Int = 0
    @Published public var whiteboardInspectorState = WhiteboardInspectorState()

    @Published public private(set) var sqlDDLCanvasSource: String = ""
    @Published public private(set) var sqlDDLImportRevision: UInt64 = 0
    @Published public var sqlDDLSyntax: SQLSchemaSyntax = .sql
    @Published public var sqlDDLDialect: SQLDialect = .postgresql
    @Published public var sqlDDLTableCount: Int = 0
    @Published public var sqlDDLRelationCount: Int = 0
    @Published public var sqlDDLInspectorState = SQLDDLInspectorState()

    @Published public var jsonDataFlavor: StructuredDataFlavor = .json
    @Published public var jsonDataNodeCount: Int = 0
    @Published public var pgDockerConfig: PGDockerConfig = PGDockerConfig()
    @Published public var pgDockerStatus: PGDockerStatus = PGDockerStatus(
        dockerInstalled: true, daemonRunning: false, containerRunning: false, message: "Click Refresh to check Docker PostgreSQL"
    )
    @Published public var pgQueryResult: PGQueryResult?
    @Published public var isRunningPGQuery: Bool = false
    @Published public var isPGResultsDrawerVisible: Bool = false
    @Published public var pgSelectedDatabase: String = "sandbox"
    @Published public var localPGProfiles: [PGLocalMigrationProfile] = PGDockerRunner.loadLocalProfiles()
    @Published public var sqlWorkbenchMode: SQLWorkbenchViewMode = .erDiagram
    @Published public var sqlConsoleSplitRatio: CGFloat = 0.42
    @Published public var pgCatalogsByDatabase: [String: PGDatabaseCatalog] = [:]
    @Published public var isLoadingPGCatalog: Bool = false
    @Published public var pgQueryHistory: [PGQueryHistoryItem] = []
    @Published public var pgResultsTab: PGResultsTab = .data
    @Published public var pgPreviewRowLimit: Int = 100
    public var editorSelectedRange: NSRange = NSRange(location: 0, length: 0)
    @Published public var insertTextTrigger: (text: String, nonce: UUID)?
    @Published public var markdownFormatTrigger: (action: MarkdownFormatAction, nonce: UUID)? = nil
    @Published public var editorUtilityTrigger: (action: EditorTextUtilityAction, nonce: UUID)? = nil
    public var markdownExportBridge: MarkdownExportBridge? = nil

    @Published public var lastValidSVG: String = ""
    @Published public private(set) var lastValidSourceLineOffset: Int = 0
    @Published public var rawErrorSVG: String?
    @Published public var showRawErrorDiagram: Bool = false
    @Published public var syntaxError: DiagramSyntaxError?
    @Published public var diagramPixelSize: CGSize = .zero
    @Published public var renderDurationMs: Int = 0
    @Published public var isRendering: Bool = false
    @Published public var engineErrorMessage: String?

    @Published public var zoomPercent: Int = 100
    @Published public var canvasBackdrop: CanvasBackdrop = .grid {
        didSet {
            if hasFinishedInit && oldValue != canvasBackdrop {
                persistWindowLayoutPreferences()
            }
        }
    }
    @Published public var whiteboardSnapToGrid: Bool = true {
        didSet {
            if hasFinishedInit && oldValue != whiteboardSnapToGrid {
                persistWindowLayoutPreferences()
            }
        }
    }
    @Published public var appearanceTheme: StudioAppearanceTheme = .system
    public let editorTelemetry = EditorTelemetryStore()
    public var cursorLine: Int {
        get { editorTelemetry.cursorLine }
        set {
            if editorTelemetry.cursorLine != newValue {
                editorTelemetry.cursorLine = newValue
                if currentFileURL != nil && isTextVisible {
                    recordCodeReadingLine(newValue)
                }
            }
        }
    }
    public var cursorColumn: Int {
        get { editorTelemetry.cursorColumn }
        set { if editorTelemetry.cursorColumn != newValue { editorTelemetry.cursorColumn = newValue } }
    }
    @Published public var bpmnElementCount: Int = 0
    @Published public var webPreviewRevision: UInt64 = 0
    @Published public var swaggerEndpointCount: Int = 0
    @Published public var swaggerSpecTitle: String?
    @Published public var markdownWordCount: Int = 0
    @Published public var markdownEmbeddedDiagramsJSON: String = "[]"
    @Published public var markdownEmbeddedDiagramsRevision: UInt64 = 0
    public var lineCount: Int {
        get { editorTelemetry.lineCount }
        set { if editorTelemetry.lineCount != newValue { editorTelemetry.lineCount = newValue } }
    }
    @Published public var isSidebarVisible: Bool = true
    @Published public var isTextVisible: Bool = true
    @Published public var isDiagramVisible: Bool = true
    @Published public var isInspectorVisible: Bool = false
    @Published public var isDiagramFullScreen: Bool = false
    @Published public var diagramPlacement: DiagramPlacement = .beside
    @Published public var sidebarWidth: CGFloat = 272
    @Published public var textSplitRatio: CGFloat = 0.44
    @Published public var verticalSplitRatio: CGFloat = 0.50
    @Published public var inspectorWidth: CGFloat = 290
    @Published public private(set) var hasActiveDocument: Bool = false
    @Published public private(set) var openEditorURLs: [URL] = []
    @Published public private(set) var previewEditorCanonicalPath: String?
    @Published public var isOpenEditorsExpanded: Bool = true

    @Published public var workspaceFolderURL: URL?
    @Published public var workspaceScanResult: WorkspaceScanResult?
    @Published public var expandedFolderPaths: Set<String> = []
    @Published public var sidebarSearchQuery: String = ""
    @Published public var workspaceSearchQuery: String = ""
    @Published public var workspaceSearchCaseSensitive: Bool = false
    @Published public var workspaceSearchWholeWord: Bool = false
    @Published public var workspaceSearchUseRegex: Bool = false
    @Published public var workspaceSearchFileTypeFilter: WorkspaceFileTypeFilter = .all
    @Published public var workspaceSearchResult: WorkspaceSearchResult? = nil
    @Published public var isSearchingWorkspace: Bool = false
    @Published public var workspaceSearchFocusNonce: UUID = UUID()
    @Published public var explorerFileTypeFilter: WorkspaceFileTypeFilter = .all {
        didSet {
            if hasFinishedInit && oldValue != explorerFileTypeFilter {
                persistWindowLayoutPreferences()
            }
        }
    }
    @Published public var explorerChangedOnlyFilter: Bool = false
    @Published public var explorerViewMode: ExplorerViewMode = .compact {
        didSet {
            if hasFinishedInit && oldValue != explorerViewMode {
                persistWindowLayoutPreferences()
            }
        }
    }
    @Published public var isScanningWorkspace: Bool = false
    @Published public private(set) var unsavedBuffers: [String: UnsavedFileBuffer] = [:]

    @Published public var isExportSheetPresented: Bool = false
    @Published public var exportOptions: JPEGExportOptions = JPEGExportOptions()
    @Published public var isExporting: Bool = false
    @Published public var statusMessage: String?
    @Published public private(set) var statusIsWarning: Bool = false
    @Published public private(set) var navigationBackStack: [NavigationHistoryEntry] = []
    @Published public private(set) var navigationForwardStack: [NavigationHistoryEntry] = []
    @Published public var callActivityNavigationError: CallActivityNavigationError?
    @Published public var jumpToLineTrigger: (line: Int, nonce: UUID)?
    @Published public var markdownScrollTarget: MarkdownScrollTarget?
    @Published public var markdownRestoreScrollTrigger: (scrollY: Double, scrollRatio: Double, nonce: UUID)?
    @Published public var markdownScrollToTopNonce: UUID?
    @Published public var resumedReadingBannerText: String? = nil
    @Published public var showDocumentCommentHighlights: Bool = true
    @Published public var chatContextStorageMode: ChatContextStorageMode = .topographLocal
    @Published public var showDatabaseSidebarModule: Bool = true
    @Published public var showExternalCLILogsSection: Bool = true
    @Published public var aiEditReviewsByCanonicalPath: [String: AIEditReviewSnapshot] = [:]
    var preAITurnFileSnapshots: [String: String] = [:]
    var lastAITurnCompletedAt: Date = .distantPast
    @Published public var detachedChatTargetBranch: String? = nil
    var activeWorktreeHandlesByChatID: [String: TemporaryWorktreeHandle] = [:]
    @Published public var isBranchReadinessPresented: Bool = false
    @Published public var branchReadinessReport: BranchReadinessReport? = nil
    @Published public var isLoadingBranchReadiness: Bool = false
    @Published public var pendingSaveChatArtifact: SaveChatArtifactRequest? = nil
    @Published public internal(set) var cachedImpactGraph: WorkspaceImpactGraph? = nil
    var impactGraphTask: Task<Void, Never>? = nil
    static let chatContextStorageModeKey = "Topograph.ChatContextStorageMode"
    static let showDatabaseSidebarModuleKey = "Topograph.ShowDatabaseSidebarModule"
    static let showExternalCLILogsSectionKey = "Topograph.ShowExternalCLILogsSection"
    @Published public var isRebaseWizardPresented: Bool = false
    @Published public var rebasePreflightInfo: GitRebasePreflightInfo? = nil
    @Published public var rebaseDropFiles: Set<String> = []
    @Published public var rebaseAutoStash: Bool = false
    @Published public var rebaseDidStash: Bool = false
    @Published public var isGitRebaseInProgress: Bool = false
    @Published public var rebaseConflictedFiles: [String] = []
    @Published public var rebaseWizardStep: RebaseWizardStep = .preflight
    @Published public var rebaseErrorMessage: String? = nil
    @Published public var isRunningRebaseAction: Bool = false
    var cachedGitAuthorName: String? = nil
    let whiteboardCompareRasterizer = WhiteboardSVGRasterizer()
    var resumedReadingDismissTask: Task<Void, Never>?
    static let showDocumentCommentHighlightsKey = "Topograph.ShowDocumentCommentHighlights"
    @Published public var zoomFitNonce: UUID = UUID()
    @Published public var previewReloadNonce: UUID = UUID()

    @Published public private(set) var templates: [DiagramTemplate] = []
    @Published public var isTemplateManagerPresented: Bool = false
    @Published public var isSettingsPresented: Bool = false
    @Published public var isShortcutsSheetPresented: Bool = false
    @Published public var isCommandPalettePresented: Bool = false
    @Published public var isLintDiagnosticsPresented: Bool = false
    @Published public var workspaceLintReport: WorkspaceLintReport? = nil
    @Published public var isLintingWorkspace: Bool = false
    @Published public var recentWorkspaces: [RecentWorkspaceEntry] = []
    public var onRequestNewWindow: (() -> Void)?
    public var onRequestOpenFolderInNewWindow: ((URL?) -> Void)?
    public var onRequestOpenFileInNewWindow: ((URL) -> Void)?
    public var onRequestOpenManual: ((String?) -> Void)?
    public var onRequestOpenMediaLightbox: ((MarkdownMediaItem) -> Void)?
    public var onRequestOpenMediaGallery: ((MarkdownMediaItem, [MarkdownMediaItem], Int) -> Void)?
    @Published var inlineMediaViewModel: MarkdownMediaWindowViewModel? = nil
    @Published public var templateManagerInitialSelectionID: String?
    @Published public var isQuickOpenPresented: Bool = false
    @Published public var focusedTreeEntryID: String?
    @Published public var sidebarScrollToEntryRequest: (id: String, nonce: UUID)?
    @Published public var suggestedUntitledStem: String = "sequence"

    // Compare Mode State
    @Published public var isCompareModeActive: Bool = false
    @Published public var isCompareComputing: Bool = false
    @Published public var isCompareSnapshotSheetPresented: Bool = false
    @Published public var compareDocumentMode: DiagramDocumentMode = .plantUML
    @Published public var compareLens: CompareLens = .diff
    @Published public var compareBaseDescriptor: CompareSideDescriptor?
    @Published public var compareTargetDescriptor: CompareSideDescriptor?
    @Published public var compareBaseSource: String = ""
    @Published public var compareTargetSource: String = ""
    @Published public var compareBaseFileURL: URL?
    @Published public var compareTargetFileURL: URL?
    @Published public var compareReport: DiagramDiffReport?
    @Published public var compareGeneratedMigrationSQL: String? = nil
    @Published public var comparePayloadJSON: String = ""
    @Published public var comparePayloadRevision: UInt64 = 0
    @Published public var compareSessionNonce: UUID = UUID()
    @Published public var compareOnionOpacity: Double = 0.5
    @Published public var compareContextOpacity: Double = 0.36
    @Published public var compareAutoAlign: Bool = true
    @Published public var compareShowAdded: Bool = true
    @Published public var compareShowRemoved: Bool = true
    @Published public var compareShowModified: Bool = true
    @Published public var compareShowMoved: Bool = true
    @Published public var comparePreferUnifiedPlantUML: Bool = true
    @Published public var compareCanToggleUnifiedPlantUML: Bool = false
    @Published public var compareLayoutDriftPx: Double = 0
    @Published public var compareErrorMessage: String?
    @Published public var selectedDiffItemID: String?
    @Published public var focusDiffItemRequest: (id: String, nonce: UUID)?
    @Published public var isCompareBlinkingBase: Bool = false

    // Git Source Control State
    @Published public var sidebarTab: SidebarTab = .files
    @Published public var gitSnapshot: GitRepositorySnapshot = .notAGitRepo
    @Published public var isLoadingGit: Bool = false
    @Published public var gitHistoryScope: GitHistoryScope = .activeFile
    @Published public var activeFileGitCommits: [GitCommitEntry] = []
    @Published public var isLoadingActiveFileCommits: Bool = false
    @Published public var expandedGitCommitHashes: Set<String> = []
    @Published public var gitCommitFilesCache: [String: [GitCommitFileChange]] = [:]
    @Published public var loadingGitCommitHashes: Set<String> = []
    @Published public var gitShowDiagramsOnly: Bool = false
    @Published public var gitCommitMessage: String = ""
    @Published public var isRunningGitAction: Bool = false
    @Published public var gitActionStatusText: String?
    @Published public var gitLastErrorMessage: String?

    // Workbench State (Pinned Files/Folders, File Provenance, Impact Map, Split View, Branch Review)
    @Published public var pinnedCanonicalPaths: [String] = []
    @Published public var pinnedItems: [PinnedWorkspaceItem] = []
    @Published public var openReviewCountsByRelativePath: [String: Int] = [:]
    @Published public var totalOpenReviewsCached: Int = 0
    @Published public var isQuickBranchSwitcherPresented: Bool = false
    @Published public var isBranchReviewModeActive: Bool = false
    @Published public var branchReviewFiles: [GitCommitFileChange] = []
    @Published public var branchReviewIndex: Int = 0
    @Published public var secondarySplitFileURL: URL? = nil
    @Published public var secondarySplitSource: String = ""
    @Published public var secondarySplitMode: DiagramDocumentMode = .markdown
    @Published public var secondarySplitSVG: String = ""
    @Published public var secondarySplitRevision: UInt64 = 0
    @Published public var secondarySplitMarkdownEmbedsJSON: String = "[]"
    @Published public var secondarySplitMarkdownEmbedsRevision: UInt64 = 0
    @Published public var secondarySplitRatio: CGFloat = 0.40
    @Published public var isProvenancePopoverPresented: Bool = false
    @Published public var activeFileProvenance: GitFileProvenance? = nil
    @Published public var isLoadingFileProvenance: Bool = false
    @Published public var workspaceLintConfig: TopographLintConfig = TopographLintConfig()
    @Published public var isImpactMapPresented: Bool = false
    @Published public var impactGraphJSON: String = "{\"nodes\":[],\"edges\":[]}"

    // New Git Project Wizard State
    @Published public var isNewProjectSheetPresented: Bool = false
    @Published public var isProjectOnboardingActive: Bool = false
    @Published public var newProjectName: String = ""
    @Published public var newProjectFolderName: String = ""
    @Published public var newProjectParentPath: String = ""
    @Published public var newProjectIssuePrefix: String = "MAD"
    @Published public var newProjectBaseBranch: String = "main"
    @Published public var newProjectGoal: String = ""
    @Published public var newProjectModulesText: String = ""
    @Published public var newProjectLinkedRepos: [NewProjectLinkedRepoDraft] = []
    @Published public var newProjectEnableDesignCode: Bool = true
    @Published public var newProjectIncludeStarterDiagram: Bool = true
    @Published public var newProjectOpenAIChat: Bool = true
    @Published public var newProjectErrorMessage: String? = nil
    @Published public var isCreatingProject: Bool = false

    // Branch Management & Live Branch-Scoped Chat State
    @Published public var isBranchManagerPresented: Bool = false
    @Published public var newBranchIssueID: String = ""
    @Published public var newBranchSummary: String = ""
    @Published public var newBranchAutoOpenChat: Bool = true
    @Published public var pendingMergeBranch: GitBranchInfo? = nil
    @Published public var branchManagerErrorMessage: String? = nil
    @Published public var isBranchChatVisible: Bool = false
    @Published public var isBranchChatFullScreen: Bool = false
    @Published public var branchChatWidth: CGFloat = 420
    @Published public var branchChatAttachedFiles: [String] = []
    @Published public var branchChatAttachedImages: [String] = []
    @Published public var branchChatQuotedSnippets: [ChatQuoteAttachment] = []
    @Published public var branchChatQuotedSnippetsByID: [String: String] = [:]
    @Published public var pendingInlineQuoteInsert: (id: String, excerpt: String, nonce: UUID)? = nil
    @Published public var detachedChats: [BranchChatThread] = []
    @Published public var branchChats: [BranchChatThread] = []
    @Published public var activeBranchChat: BranchChatThread? = nil
    @Published public var branchChatMessages: [BranchChatMessage] = []
    @Published public var branchChatComposerText: String = ""
    @Published public var branchChatSelectedAgent: AgentKind = .antigravity
    @Published public var branchChatSelectedModel: String = ""
    @Published public var availableModelsByAgent: [AgentKind: [AgentModelOption]] = [
        .antigravity: BranchChatEngine.defaultModelOptions(for: .antigravity),
        .claude: BranchChatEngine.defaultModelOptions(for: .claude)
    ]
    @Published public var isLoadingBranchChatModels: Bool = false
    var hasLoadedLiveAgyModels: Bool = false
    @Published public var branchChatSelectedMode: BranchChatMode = .edit
    @Published public var branchChatIncludeActiveFile: Bool = true
    @Published public var streamingChatIDs: Set<String> = []
    public var isBranchChatStreaming: Bool {
        activeBranchChat.map { streamingChatIDs.contains($0.chatID) } ?? false
    }
    public var isAnyChatStreaming: Bool { !streamingChatIDs.isEmpty }
    @Published public var queuedMessagesByChatID: [String: [QueuedChatPrompt]] = [:]
    @Published public var branchMentionSelectedBranch: String = ""
    @Published public var branchFilesCache: [String: [String]] = [:]
    @Published public var isLoadingMentionBranchFiles: Bool = false
    var inFlightAssistantBuffers: [String: BranchChatMessage] = [:]
    @Published public var branchChatLastError: String? = nil
    @Published public var inlineCommentDraft: InlineCommentDraft? = nil
    @Published public var workspacePendingComments: [ReviewAnnotationThread] = []
    @Published public var workspaceAllComments: [ReviewAnnotationThread] = []
    @Published public var commentTrayFilter: CommentTrayFilter = .open
    @Published public var markdownFileCommentsRevision: UInt64 = 0
    @Published public var ephemeralPendingComments: [ReviewAnnotationThread] = []
    @Published public var excludedPendingCommentIDs: Set<String> = []
    @Published public var sentPendingCommentIDs: Set<String> = []
    @Published public var attachPendingCommentsOnSend: Bool = true
    @Published public var isPendingCommentsExpanded: Bool = true
    let branchChatEngine = BranchChatEngine()

    // Agentic Review, Traces, Walkthroughs & Code Lens State
    @Published public var hasExternalDiskConflict: Bool = false
    @Published public var lastAgentActivityBanner: String? = nil
    @Published public var agentDoctorReport: AgentDoctorReport? = nil
    @Published public var isRunningAgentSetup: Bool = false
    @Published public var agentSessions: [AgentSessionRecord] = []
    @Published public var isLoadingAgentSessions: Bool = false
    @Published public var sessionAgentFilter: SessionAgentFilter = .all
    @Published public var sessionSearchQuery: String = ""
    @Published public var activeFileLinkedSessions: [AgentSessionRecord] = []
    @Published public var selectedSessionRecord: AgentSessionRecord? = nil
    @Published public var selectedSessionTranscript: AgentTranscriptPage? = nil
    @Published public var isSessionDetailSheetPresented: Bool = false
    @Published public var isActiveDocWalkthrough: Bool = false
    @Published public var markdownWalkthroughJSON: String = "{\"isWalkthrough\":false,\"codePeeks\":[],\"evidence\":[],\"goDeeper\":[],\"pages\":[]}"
    @Published public var markdownWalkthroughRevision: UInt64 = 0
    @Published public var inspectorPanelTab: InspectorPanelTab = .inspector
    @Published public var reviewThreads: [ReviewAnnotationThread] = []
    @Published public var reviewShowAllWorkspace: Bool = false
    @Published public var draftReviewTargetKind: ReviewTargetKind = .diagramElement
    @Published public var draftReviewTargetAnchor: String = ""
    @Published public var draftReviewBody: String = ""
    @Published public var isCodeLensDrawerVisible: Bool = false
    @Published public var diagramSteps: [DiagramStepItem] = []
    @Published public var activeLensManifest: DiagramLensManifest? = nil
    @Published public var selectedLensID: String = ""
    @Published public var selectedCodeLensRepoAlias: String = ""
    @Published public var selectedCodeLensDiffScope: CodeLensDiffScopeChoice = .workingTree
    @Published public var filterDiffByActiveStep: Bool = false
    @Published public var activeStepIndex: Int = 0
    @Published public var isStepScrubPlaying: Bool = false
    @Published public var highlightedDiagramSourceLine: Int? = nil
    @Published public var highlightedBPMNElementID: String? = nil
    @Published public var codeLensDiffResult: CodeDiffResult? = nil
    @Published public var isLoadingCodeLensDiff: Bool = false
    let fileWatcher = WorkspaceFileWatcher()
    var stepScrubTimer: Timer? = nil

    var mermaidExportBridge: MermaidExportBridge?
    var likeC4ExportBridge: LikeC4ExportBridge?
    public var likeC4ActiveViewId: String?
    var compareRevision: UInt64 = 0
    var compareTask: Task<Void, Never>?
    var gitRefreshTask: Task<Void, Never>?
    var gitFileHistoryTask: Task<Void, Never>?
    var savedPaneVisibilityBeforeCompare: (text: Bool, diagram: Bool, inspector: Bool)?

    public let renderService: PlantUMLRenderService
    public let templateStore: TemplateStore

    private struct WindowLayoutPreferences: Codable {
        var diagramPlacement: String
        var isSidebarVisible: Bool
        var sidebarTab: String
        var isDiagramVisible: Bool
        var plantUMLTextVisible: Bool
        var plantUMLInspectorVisible: Bool
        var bpmnTextVisible: Bool
        var bpmnInspectorVisible: Bool
        var markdownTextVisible: Bool
        var markdownInspectorVisible: Bool
        var swaggerTextVisible: Bool
        var swaggerInspectorVisible: Bool
        var sidebarWidth: Double
        var textSplitRatio: Double
        var verticalSplitRatio: Double
        var inspectorWidth: Double
        var canvasBackdrop: String
        var explorerViewMode: String?
        var explorerFileTypeFilter: String?
        var whiteboardTextVisible: Bool?
        var whiteboardInspectorVisible: Bool?
        var whiteboardSnapToGrid: Bool?
        var sqlDDLTextVisible: Bool?
        var sqlDDLInspectorVisible: Bool?
        var jsonDataTextVisible: Bool?
        var jsonDataInspectorVisible: Bool?
        var pgDockerConfig: PGDockerConfig?
        var sqlConsoleSplitRatio: Double?
    }

    private static let lastWorkspaceFolderDefaultsKey = "Topograph.lastOpenedWorkspaceFolderPath"
    private static let lastExpandedFoldersDefaultsKey = "Topograph.lastExpandedFolderPaths"
    private static let appearanceThemeDefaultsKey = "Topograph.appearanceTheme"
    private static let windowLayoutDefaultsKey = "Topograph.windowLayoutPreferences"
    private static let legacyLastWorkspaceFolderDefaultsKey = "PlantUMLStudio.lastOpenedWorkspaceFolderPath"
    private static let legacyLastExpandedFoldersDefaultsKey = "PlantUMLStudio.lastExpandedFolderPaths"
    private static let legacyAppearanceThemeDefaultsKey = "PlantUMLStudio.appearanceTheme"
    private static let legacyBundleIdentifier = "com.plantumlstudio.app"

    let userDefaults: UserDefaults
    let shouldPersistPreferences: Bool
    private var hasFinishedInit = false
    private var isSyncingFromEditor = false
    private var isSyncingFromInspector = false
    private var isSyncingFromBPMNCanvas = false
    private var isSyncingFromWhiteboardCanvas = false
    private var isSyncingFromSQLDDLCanvas = false
    private var bpmnSessionTextVisible: Bool = false
    private var bpmnSessionInspectorVisible: Bool = false
    private var whiteboardSessionTextVisible: Bool = false
    private var whiteboardSessionInspectorVisible: Bool = true
    private var sqlDDLSessionTextVisible: Bool = true
    private var sqlDDLSessionInspectorVisible: Bool = true
    private var jsonDataSessionTextVisible: Bool = true
    private var jsonDataSessionInspectorVisible: Bool = false
    private var plantUMLSessionTextVisible: Bool = true
    private var plantUMLSessionInspectorVisible: Bool = false
    private var markdownSessionTextVisible: Bool = true
    private var markdownSessionInspectorVisible: Bool = false
    private var swaggerSessionTextVisible: Bool = false
    private var swaggerSessionInspectorVisible: Bool = false
    private var diagramZoomPercent: Int = 100
    private var webDocZoomPercent: Int = 100
    var currentSavedBaseline: String?
    private var untitledSessionID = UUID()
    private var renderTask: Task<Void, Never>?
    private var bpmnImportTask: Task<Void, Never>?
    private var whiteboardImportTask: Task<Void, Never>?
    private var sqlDDLImportTask: Task<Void, Never>?
    var webPreviewTask: Task<Void, Never>?
    private var markdownDiagramTask: Task<Void, Never>?
    private var markdownPlantUMLCache: [String: (svg: String?, error: String?)] = [:]
    private var workspaceSearchTask: Task<Void, Never>?
    private var renderRevision: UInt64 = 0
    weak var bpmnBridge: BPMNCanvasBridge?
    weak var whiteboardBridge: WhiteboardCanvasBridge?
    weak var sqlDDLBridge: SQLDDLCanvasBridge?
    weak var jsonDataBridge: JSONDataBridge?
    private var statusClearTask: Task<Void, Never>?
    private var workspaceScanTask: Task<Void, Never>?
    private var folderWatchRefreshTask: Task<Void, Never>?
    var branchChatLoadTask: Task<Void, Never>?
    var agentSessionsTask: Task<Void, Never>?
    var linkedSessionsTask: Task<Void, Never>?
    var walkthroughTask: Task<Void, Never>?
    var fileProvenanceTask: Task<Void, Never>?
    var secondarySplitRenderTask: Task<Void, Never>?
    var lastAppActiveRefreshTime: Date = .distantPast
    var lastKnownGitFingerprint: String = ""
    private var appActiveObserver: NSObjectProtocol?
    private var recentWorkspacesObserver: NSObjectProtocol?

    public init(
        templateStore: TemplateStore? = nil,
        userDefaults: UserDefaults? = nil,
        renderService: PlantUMLRenderService = PlantUMLRenderService(),
        shouldRestoreWorkspaceOnLaunch: Bool? = nil
    ) {
        self.renderService = renderService
        let isSelfTest = CommandLine.arguments.contains("--self-test-ui")
        let resolvedStore: TemplateStore
        if let templateStore {
            resolvedStore = templateStore
        } else if isSelfTest {
            let tempStoreURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("TopographSelfTest-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("templates.json", isDirectory: false)
            resolvedStore = TemplateStore(storageURL: tempStoreURL)
        } else {
            resolvedStore = TemplateStore()
        }

        let resolvedDefaults: UserDefaults
        if let userDefaults {
            resolvedDefaults = userDefaults
        } else if isSelfTest {
            resolvedDefaults = UserDefaults(suiteName: "com.topograph.selftest.\(UUID().uuidString)") ?? .standard
        } else {
            resolvedDefaults = .standard
        }

        let restoreWorkspace = shouldRestoreWorkspaceOnLaunch ?? !isSelfTest

        self.templateStore = resolvedStore
        self.userDefaults = resolvedDefaults
        self.shouldPersistPreferences = !isSelfTest || (userDefaults != nil)
        if userDefaults == nil && !isSelfTest {
            Self.migrateLegacyDefaultsIfNeeded(into: resolvedDefaults)
        }
        if let savedThemeRaw = resolvedDefaults.string(forKey: Self.appearanceThemeDefaultsKey),
           let savedTheme = StudioAppearanceTheme.fromPersistedRawValue(savedThemeRaw) {
            self.appearanceTheme = savedTheme
        } else {
            self.appearanceTheme = .system
        }
        if let savedHighlights = resolvedDefaults.object(forKey: Self.showDocumentCommentHighlightsKey) as? Bool {
            self.showDocumentCommentHighlights = savedHighlights
        } else {
            self.showDocumentCommentHighlights = true
        }
        if let savedModeRaw = resolvedDefaults.string(forKey: Self.chatContextStorageModeKey),
           let savedMode = ChatContextStorageMode(rawValue: savedModeRaw) {
            self.chatContextStorageMode = savedMode
        }
        if let savedDB = resolvedDefaults.object(forKey: Self.showDatabaseSidebarModuleKey) as? Bool {
            self.showDatabaseSidebarModule = savedDB
        }
        if let savedLogs = resolvedDefaults.object(forKey: Self.showExternalCLILogsSectionKey) as? Bool {
            self.showExternalCLILogsSection = savedLogs
        }

        let loadedTemplates = resolvedStore.loadTemplates()
        let firstTemplate = loadedTemplates.first ?? TemplateStore.factoryBuiltIns[0]
        self.templates = loadedTemplates
        self.suggestedUntitledStem = firstTemplate.kind.suggestedFileStem
        if isSelfTest {
            self.hasActiveDocument = true
            self.isInspectorVisible = true
            self.sourceCode = firstTemplate.code
            self.currentSavedBaseline = firstTemplate.code
            self.params = DiagramParamsSyncEngine.parse(from: firstTemplate.code)
        } else {
            self.hasActiveDocument = false
            self.sourceCode = ""
            self.currentSavedBaseline = nil
            self.params = DiagramParameters()
        }
        self.refreshLineCount()

        self.appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.workspaceFolderURL != nil else { return }
                let now = Date()
                guard now.timeIntervalSince(self.lastAppActiveRefreshTime) >= 3.0 else { return }
                self.lastAppActiveRefreshTime = now
                if let repoRoot = self.gitSnapshot.repoRootURL {
                    let fp = GitService.repoStateFingerprint(repoRootURL: repoRoot)
                    if fp != self.lastKnownGitFingerprint {
                        self.lastKnownGitFingerprint = fp
                        self.refreshGitStatus()
                    }
                }
                self.refreshWorkspaceTree(silent: true, runLint: false)
            }
        }

        if self.shouldPersistPreferences {
            self.recentWorkspaces = RecentWorkspacesStore.load(userDefaults: resolvedDefaults)
            self.recentWorkspacesObserver = NotificationCenter.default.addObserver(
                forName: RecentWorkspacesStore.didChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.recentWorkspaces = RecentWorkspacesStore.load(userDefaults: self.userDefaults)
                }
            }
        }

        if restoreWorkspace {
            restoreLastWorkspaceIfAvailable()
        }
        if !isSelfTest || (userDefaults != nil) {
            restoreWindowLayoutPreferences()
        }
        if isSelfTest {
            scheduleRender(debounceNs: 10_000_000)
        }
        self.hasFinishedInit = true
    }

    public var builtInTemplates: [DiagramTemplate] {
        templates.filter(\.isBuiltIn)
    }

    public var customTemplates: [DiagramTemplate] {
        templates.filter { !$0.isBuiltIn }
    }

    public func isTemplateCustomized(_ template: DiagramTemplate) -> Bool {
        template.isBuiltIn && templateStore.isBuiltInCustomized(id: template.id)
    }

    public var displayedSVG: String {
        if syntaxError != nil && showRawErrorDiagram, let rawErrorSVG, !rawErrorSVG.isEmpty {
            return rawErrorSVG
        }
        return lastValidSVG
    }

    public var defaultUntitledFilename: String {
        switch documentMode {
        case .bpmn: return "Untitled.bpmn"
        case .whiteboard: return "Untitled.drawio"
        case .mermaid: return "Untitled.mmd"
        case .likeC4: return "Untitled.c4"
        case .sqlDDL: return sqlDDLSyntax == .dbml ? "Untitled.dbml" : "Untitled.sql"
        case .markdown: return "Untitled.md"
        case .swagger: return "swagger.json"
        case .jsonData: return "Untitled.\(jsonDataFlavor.defaultExtension)"
        case .plantUML: return "Untitled.puml"
        }
    }

    public var windowTitle: String {
        guard hasActiveDocument else { return "Topograph" }
        let filename = currentFileURL?.lastPathComponent ?? defaultUntitledFilename
        return isDirty ? "\(filename) — Edited" : filename
    }

    public var windowSubtitle: String {
        workspaceFolderURL?.lastPathComponent ?? ""
    }

    public var documentBaseName: String {
        if let url = currentFileURL {
            return url.deletingPathExtension().lastPathComponent
        }
        return suggestedUntitledStem
    }

    public var visibleWorkspaceEntries: [FlatTreeEntry] {
        guard let scan = workspaceScanResult else { return [] }
        let base: [FlatTreeEntry]
        if explorerChangedOnlyFilter && isGitRepository {
            let changedSet = gitSnapshot.changedFilesVsBaseCanonicalPaths.union(unsavedBuffers.keys)
            let q = sidebarSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            base = Self.flattenChangedOnly(
                children: scan.rootNode.children,
                depth: 0,
                changedCanonicalPaths: changedSet,
                searchQuery: q,
                fileTypeFilter: explorerFileTypeFilter
            )
        } else {
            base = WorkspaceScanner.flattenVisible(
                root: scan.rootNode,
                expandedPaths: expandedFolderPaths,
                searchQuery: sidebarSearchQuery,
                fileTypeFilter: explorerFileTypeFilter
            )
        }
        return base.filter { entry in
            let name = entry.node.name
            if name.hasSuffix(DiagramLensStore.sidecarSuffix) { return false }
            if name == WalkthroughBoardSupport.attachmentsFolderName { return false }
            return true
        }
    }

    private static func flattenChangedOnly(
        children: [FileTreeNode],
        depth: Int,
        changedCanonicalPaths: Set<String>,
        searchQuery: String,
        fileTypeFilter: WorkspaceFileTypeFilter
    ) -> [FlatTreeEntry] {
        var result: [FlatTreeEntry] = []
        for node in children {
            if node.isDirectory {
                let nested = flattenChangedOnly(
                    children: node.children,
                    depth: depth + 1,
                    changedCanonicalPaths: changedCanonicalPaths,
                    searchQuery: searchQuery,
                    fileTypeFilter: fileTypeFilter
                )
                if !nested.isEmpty {
                    result.append(FlatTreeEntry(node: node, depth: depth, isExpanded: true))
                    result.append(contentsOf: nested)
                }
            } else {
                let canon = WorkspaceScanner.canonicalPath(for: node.url)
                guard changedCanonicalPaths.contains(canon) else { continue }
                guard fileTypeFilter.matches(node) else { continue }
                if !searchQuery.isEmpty && !node.name.localizedCaseInsensitiveContains(searchQuery) {
                    continue
                }
                result.append(FlatTreeEntry(node: node, depth: depth, isExpanded: false))
            }
        }
        return result
    }

    public var workspaceRelativeFilePaths: [String] {
        guard let scan = workspaceScanResult else { return [] }
        var out: [String] = []
        func walk(_ nodes: [FileTreeNode], prefix: String) {
            for node in nodes {
                let rel = prefix.isEmpty ? node.name : "\(prefix)/\(node.name)"
                if node.isDirectory {
                    if node.name == WalkthroughBoardSupport.attachmentsFolderName { continue }
                    walk(node.children, prefix: rel)
                } else {
                    if node.name.hasSuffix(DiagramLensStore.sidecarSuffix) { continue }
                    out.append(rel)
                }
            }
        }
        walk(scan.rootNode.children, prefix: "")
        return out
    }

    public var workspaceRelativeFilePathSet: Set<String> {
        Set(workspaceRelativeFilePaths)
    }

    public var activeCanonicalFilePath: String? {
        currentFileURL.map(WorkspaceScanner.canonicalPath(for:))
    }

    public var activeDocumentIdentity: String {
        activeCanonicalFilePath ?? "untitled-\(untitledSessionID.uuidString)"
    }

    public var activeFileBreadcrumbs: [PathBreadcrumbSegment] {
        guard let rootURL = workspaceFolderURL else {
            let fileURL = currentFileURL ?? URL(fileURLWithPath: "/\(defaultUntitledFilename)")
            let name = currentFileURL?.lastPathComponent ?? defaultUntitledFilename
            return [
                PathBreadcrumbSegment(
                    id: currentFileURL.map(WorkspaceScanner.canonicalPath(for:)) ?? activeDocumentIdentity,
                    name: name,
                    url: fileURL,
                    isDirectory: false,
                    isActiveFile: true
                )
            ]
        }

        let rootCanonical = WorkspaceScanner.canonicalPath(for: rootURL)
        var segments: [PathBreadcrumbSegment] = [
            PathBreadcrumbSegment(
                id: rootCanonical,
                name: rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent,
                url: rootURL,
                isDirectory: true,
                isActiveFile: false
            )
        ]

        guard let fileURL = currentFileURL else {
            segments.append(
                PathBreadcrumbSegment(
                    id: activeDocumentIdentity,
                    name: defaultUntitledFilename,
                    url: rootURL.appendingPathComponent(defaultUntitledFilename),
                    isDirectory: false,
                    isActiveFile: true
                )
            )
            return segments
        }

        let fileCanonical = WorkspaceScanner.canonicalPath(for: fileURL)
        let rootPrefix = rootCanonical.hasSuffix("/") ? rootCanonical : rootCanonical + "/"
        if fileCanonical.hasPrefix(rootPrefix) {
            let relative = String(fileCanonical.dropFirst(rootPrefix.count))
            let parts = relative.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            var rollingURL = rootURL
            for (idx, part) in parts.enumerated() {
                let isLast = idx == parts.count - 1
                rollingURL = rollingURL.appendingPathComponent(part, isDirectory: !isLast)
                segments.append(
                    PathBreadcrumbSegment(
                        id: WorkspaceScanner.canonicalPath(for: rollingURL),
                        name: part,
                        url: rollingURL,
                        isDirectory: !isLast,
                        isActiveFile: isLast
                    )
                )
            }
            return segments
        }

        return [
            PathBreadcrumbSegment(
                id: fileCanonical,
                name: fileURL.lastPathComponent,
                url: fileURL,
                isDirectory: false,
                isActiveFile: true
            )
        ]
    }

    public var hasAnyUnsavedChanges: Bool {
        isDirty || !unsavedBuffers.isEmpty
    }

    public var dirtyCanonicalPaths: Set<String> {
        Set(unsavedBuffers.keys)
    }

    public func hasUnsavedChanges(forCanonicalPath path: String) -> Bool {
        unsavedBuffers[path] != nil
    }

    public func directoryHasUnsavedChanges(_ node: FileTreeNode) -> Bool {
        WorkspaceScanner.containsDescendant(in: node, matchingCanonicalPaths: dirtyCanonicalPaths)
    }

    private var effectiveRenderDocumentURL: URL? {
        currentFileURL ?? workspaceFolderURL?.appendingPathComponent("Untitled.puml")
    }

    public func updateCodeFromEditor(_ newCode: String) {
        guard !isSyncingFromInspector && !isSyncingFromBPMNCanvas && !isSyncingFromWhiteboardCanvas && !isSyncingFromSQLDDLCanvas else { return }
        guard newCode != sourceCode else { return }

        isSyncingFromEditor = true
        sourceCode = newCode
        refreshLineCount()
        if documentMode == .plantUML {
            params = DiagramParamsSyncEngine.parse(from: newCode)
        }
        syncActiveBufferDirtyState()
        isSyncingFromEditor = false

        switch documentMode {
        case .bpmn:
            scheduleBPMNImportFromEditor(debounceNs: 220_000_000)
        case .mermaid:
            scheduleMermaidPreviewRefresh(debounceNs: 160_000_000)
        case .likeC4:
            scheduleLikeC4PreviewRefresh(debounceNs: 220_000_000)
        case .whiteboard:
            scheduleWhiteboardImportFromEditor(debounceNs: 220_000_000)
        case .sqlDDL:
            scheduleSQLDDLImportFromEditor(debounceNs: 220_000_000)
        case .plantUML:
            scheduleRender(debounceNs: 120_000_000)
        case .markdown:
            scheduleMarkdownPreviewRefresh(debounceNs: 150_000_000)
        case .swagger:
            scheduleSwaggerPreviewRefresh(debounceNs: 250_000_000)
        case .jsonData:
            scheduleJSONDataPreviewRefresh(debounceNs: 180_000_000)
        }
        syncActiveDocumentIntoCompareIfNeeded()
    }

    public func updateParamsFromInspector(_ newParams: DiagramParameters) {
        guard documentMode == .plantUML else { return }
        guard !isSyncingFromEditor else { return }
        guard newParams != params else { return }

        isSyncingFromInspector = true
        params = newParams
        let updatedCode = DiagramParamsSyncEngine.apply(newParams, to: sourceCode)
        if updatedCode != sourceCode {
            sourceCode = updatedCode
            refreshLineCount()
            syncActiveBufferDirtyState()
        }
        isSyncingFromInspector = false

        scheduleRender(debounceNs: 80_000_000)
        syncActiveDocumentIntoCompareIfNeeded()
    }

    public func attachBPMNBridge(_ bridge: BPMNCanvasBridge?) {
        self.bpmnBridge = bridge
    }

    public func updateCodeFromBPMNCanvas(_ newXML: String, diagramSize: CGSize, elementCount: Int = 0) {
        guard documentMode == .bpmn else { return }
        if diagramSize.width > 0 && diagramSize.height > 0 {
            diagramPixelSize = diagramSize
        }
        if elementCount > 0 {
            bpmnElementCount = elementCount
        }
        guard newXML != sourceCode else { return }

        isSyncingFromBPMNCanvas = true
        sourceCode = newXML
        refreshLineCount()
        syntaxError = nil
        syncActiveBufferDirtyState()
        isSyncingFromBPMNCanvas = false
    }

    public func handleBPMNRendered(size: CGSize, durationMs: Int, zoomPercent: Int, elementCount: Int = 0) {
        guard documentMode == .bpmn else { return }
        isRendering = false
        syntaxError = nil
        engineErrorMessage = nil
        renderDurationMs = durationMs
        if size.width > 0 && size.height > 0 {
            diagramPixelSize = size
        }
        if zoomPercent > 0 {
            self.zoomPercent = zoomPercent
        }
        if elementCount > 0 {
            bpmnElementCount = elementCount
        }
    }

    public func handleBPMNImportError(_ error: DiagramSyntaxError) {
        guard documentMode == .bpmn else { return }
        isRendering = false
        syntaxError = error
    }

    private func scheduleBPMNImportFromEditor(debounceNs: UInt64 = 220_000_000) {
        let codeSnapshot = sourceCode
        bpmnImportTask?.cancel()
        bpmnImportTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: debounceNs)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.documentMode == .bpmn else { return }
            if let err = BPMNXMLValidator.validate(codeSnapshot) {
                self.isRendering = false
                self.syntaxError = err
            } else {
                self.syntaxError = nil
                self.engineErrorMessage = nil
                self.isRendering = true
                self.bpmnCanvasXML = codeSnapshot
                self.bpmnImportRevision &+= 1
            }
        }
    }

    public func attachWhiteboardBridge(_ bridge: WhiteboardCanvasBridge?) {
        self.whiteboardBridge = bridge
    }

    public func updateCodeFromWhiteboardCanvas(_ newXML: String, diagramSize: CGSize, elementCount: Int = 0) {
        guard documentMode == .whiteboard else { return }
        if diagramSize.width > 0 && diagramSize.height > 0 {
            diagramPixelSize = diagramSize
        }
        whiteboardElementCount = elementCount
        guard newXML != sourceCode else { return }

        isSyncingFromWhiteboardCanvas = true
        sourceCode = newXML
        refreshLineCount()
        syntaxError = nil
        syncActiveBufferDirtyState()
        isSyncingFromWhiteboardCanvas = false
    }

    public func handleWhiteboardRendered(size: CGSize, durationMs: Int, zoomPercent: Int, elementCount: Int = 0) {
        guard documentMode == .whiteboard else { return }
        isRendering = false
        syntaxError = nil
        engineErrorMessage = nil
        renderDurationMs = durationMs
        if size.width > 0 && size.height > 0 {
            diagramPixelSize = size
        }
        if zoomPercent > 0 {
            self.zoomPercent = zoomPercent
        }
        whiteboardElementCount = elementCount
    }

    public func handleWhiteboardImportError(_ error: DiagramSyntaxError) {
        guard documentMode == .whiteboard else { return }
        isRendering = false
        syntaxError = error
    }

    public func handleWhiteboardSelectionChanged(_ state: WhiteboardInspectorState) {
        guard documentMode == .whiteboard else { return }
        whiteboardInspectorState = state
        if whiteboardSnapToGrid != state.canvas.snapToGrid {
            whiteboardSnapToGrid = state.canvas.snapToGrid
        }
    }

    public func applyWhiteboardStyle(_ patch: [String: Any]) {
        guard documentMode == .whiteboard else { return }
        whiteboardBridge?.applyStylePatch(patch)
    }

    public func applyWhiteboardGeometry(_ patch: [String: Any]) {
        guard documentMode == .whiteboard else { return }
        whiteboardBridge?.applyGeometryPatch(patch)
    }

    public func runWhiteboardAction(_ action: String, value: Any? = nil) {
        guard documentMode == .whiteboard else { return }
        whiteboardBridge?.runAction(action, value: value)
    }

    private func scheduleWhiteboardImportFromEditor(debounceNs: UInt64 = 220_000_000) {
        let codeSnapshot = sourceCode
        whiteboardImportTask?.cancel()
        whiteboardImportTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: debounceNs)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.documentMode == .whiteboard else { return }
            if let err = WhiteboardXMLValidator.validate(codeSnapshot) {
                self.isRendering = false
                self.syntaxError = err
            } else {
                self.syntaxError = nil
                self.engineErrorMessage = nil
                self.isRendering = true
                self.whiteboardCanvasXML = codeSnapshot
                self.whiteboardImportRevision &+= 1
            }
        }
    }

    public func attachSQLDDLBridge(_ bridge: SQLDDLCanvasBridge?) {
        self.sqlDDLBridge = bridge
    }

    public func updateCodeFromSQLDDLCanvas(
        _ newCode: String,
        syntax: SQLSchemaSyntax,
        dialect: SQLDialect,
        diagramSize: CGSize,
        tableCount: Int,
        relationCount: Int
    ) {
        guard documentMode == .sqlDDL else { return }
        if diagramSize.width > 0 && diagramSize.height > 0 {
            diagramPixelSize = diagramSize
        }
        sqlDDLSyntax = syntax
        sqlDDLDialect = dialect
        sqlDDLTableCount = tableCount
        sqlDDLRelationCount = relationCount
        guard newCode != sourceCode else { return }

        isSyncingFromSQLDDLCanvas = true
        sourceCode = newCode
        refreshLineCount()
        syntaxError = nil
        syncActiveBufferDirtyState()
        isSyncingFromSQLDDLCanvas = false
    }

    public func handleSQLDDLRendered(
        size: CGSize,
        durationMs: Int,
        zoomPercent: Int,
        tableCount: Int,
        relationCount: Int,
        syntax: SQLSchemaSyntax,
        dialect: SQLDialect
    ) {
        guard documentMode == .sqlDDL else { return }
        isRendering = false
        syntaxError = nil
        engineErrorMessage = nil
        renderDurationMs = durationMs
        if size.width > 0 && size.height > 0 {
            diagramPixelSize = size
        }
        if zoomPercent > 0 {
            self.zoomPercent = zoomPercent
        }
        sqlDDLTableCount = tableCount
        sqlDDLRelationCount = relationCount
        sqlDDLSyntax = syntax
        sqlDDLDialect = dialect
    }

    public func handleSQLDDLImportError(_ error: DiagramSyntaxError) {
        guard documentMode == .sqlDDL else { return }
        isRendering = false
        syntaxError = error
    }

    public func handleSQLDDLSelectionChanged(_ state: SQLDDLInspectorState) {
        guard documentMode == .sqlDDL else { return }
        sqlDDLInspectorState = state
        sqlDDLSyntax = state.syntax
        sqlDDLDialect = state.dialect
        sqlDDLTableCount = state.tableCount
        sqlDDLRelationCount = state.relationCount
    }

    public func runSQLDDLAction(_ action: String, payload: Any? = nil) {
        guard documentMode == .sqlDDL else { return }
        sqlDDLBridge?.runAction(action, payload: payload)
    }

    public func openGeneratedPlantUMLER(_ pumlCode: String) {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        suggestedUntitledStem = "\(documentBaseName)-er"
        loadFreshContent(pumlCode, url: nil, savedBaseline: nil, dirty: true, preferredMode: .plantUML)
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        showTransientStatus("Opened generated PlantUML ER diagram")
    }

    public func copyFormattedSQLToClipboard(dialect: SQLDialect? = nil) {
        guard documentMode == .sqlDDL, let bridge = sqlDDLBridge else { return }
        let targetDialect = dialect ?? sqlDDLDialect
        Task {
            do {
                let sql = try await bridge.exportFormattedSQL(dialect: targetDialect.rawValue)
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(sql, forType: .string)
                showTransientStatus("Copied formatted \(targetDialect.displayName) DDL to clipboard")
            } catch {
                showTransientStatus(error.localizedDescription, isWarning: true)
            }
        }
    }

    public func copyFormattedDBMLToClipboard() {
        guard documentMode == .sqlDDL, let bridge = sqlDDLBridge else { return }
        Task {
            do {
                let dbml = try await bridge.exportFormattedDBML()
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(dbml, forType: .string)
                showTransientStatus("Copied DBML schema to clipboard")
            } catch {
                showTransientStatus(error.localizedDescription, isWarning: true)
            }
        }
    }

    private func scheduleSQLDDLImportFromEditor(debounceNs: UInt64 = 220_000_000) {
        let codeSnapshot = sourceCode
        let urlSnapshot = currentFileURL
        sqlDDLImportTask?.cancel()
        sqlDDLImportTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: debounceNs)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.documentMode == .sqlDDL else { return }
            if let err = SQLDDLValidator.validate(codeSnapshot) {
                self.isRendering = false
                self.syntaxError = err
            } else {
                self.syntaxError = nil
                self.engineErrorMessage = nil
                self.sqlDDLSyntax = SQLDDLSupport.detectSyntax(for: urlSnapshot, content: codeSnapshot)
                self.sqlDDLDialect = SQLDDLSupport.detectDialect(from: codeSnapshot)
                self.isRendering = true
                self.sqlDDLCanvasSource = codeSnapshot
                self.sqlDDLImportRevision &+= 1
            }
        }
    }

    private func scheduleMarkdownPreviewRefresh(debounceNs: UInt64 = 150_000_000) {
        let mdSnapshot = sourceCode
        let fileURLSnapshot = effectiveRenderDocumentURL
        webPreviewTask?.cancel()
        webPreviewTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: debounceNs)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.documentMode == .markdown else { return }
            self.syntaxError = nil
            self.engineErrorMessage = nil
            self.refreshMarkdownEmbeddedDiagrams(for: mdSnapshot, fileURL: fileURLSnapshot)
            self.webPreviewRevision &+= 1
        }
    }

    private func refreshMarkdownEmbeddedDiagrams(for markdown: String, fileURL: URL?) {
        markdownDiagramTask?.cancel()
        let blocks = MarkdownPlantUMLSupport.extractBlocks(from: markdown)

        func publish(blocks: [MarkdownPlantUMLBlock], transientErrors: [String: String] = [:], markUncachedPending: Bool) {
            let entries: [MarkdownEmbeddedDiagramEntry] = blocks.map { block in
                if let cached = markdownPlantUMLCache[block.contentHash] {
                    return MarkdownEmbeddedDiagramEntry(
                        index: block.index,
                        hash: block.contentHash,
                        svg: cached.svg,
                        error: cached.error,
                        startLine: block.startLine,
                        pending: false
                    )
                }
                if let transient = transientErrors[block.contentHash] {
                    return MarkdownEmbeddedDiagramEntry(
                        index: block.index,
                        hash: block.contentHash,
                        svg: nil,
                        error: transient,
                        startLine: block.startLine,
                        pending: false
                    )
                }
                return MarkdownEmbeddedDiagramEntry(
                    index: block.index,
                    hash: block.contentHash,
                    svg: nil,
                    error: nil,
                    startLine: block.startLine,
                    pending: markUncachedPending
                )
            }
            if let data = try? JSONEncoder().encode(entries),
               let json = String(data: data, encoding: .utf8) {
                markdownEmbeddedDiagramsJSON = json
            } else {
                markdownEmbeddedDiagramsJSON = "[]"
            }
            markdownEmbeddedDiagramsRevision &+= 1
        }

        if blocks.isEmpty {
            markdownEmbeddedDiagramsJSON = "[]"
            markdownEmbeddedDiagramsRevision &+= 1
            return
        }

        var uncachedUnique: [MarkdownPlantUMLBlock] = []
        var seenHashes: Set<String> = []
        for block in blocks {
            if markdownPlantUMLCache[block.contentHash] == nil && !seenHashes.contains(block.contentHash) {
                seenHashes.insert(block.contentHash)
                uncachedUnique.append(block)
            }
        }

        publish(blocks: blocks, markUncachedPending: !uncachedUnique.isEmpty)
        guard !uncachedUnique.isEmpty else { return }

        let targetMarkdown = markdown
        markdownDiagramTask = Task { [weak self] in
            var transientErrors: [String: String] = [:]
            for block in uncachedUnique {
                guard let self, !Task.isCancelled, self.documentMode == .markdown, self.sourceCode == targetMarkdown else {
                    return
                }
                do {
                    let result = try await self.renderService.renderSVG(source: block.normalizedSource, documentURL: fileURL)
                    guard !Task.isCancelled, self.documentMode == .markdown, self.sourceCode == targetMarkdown else {
                        return
                    }
                    if self.markdownPlantUMLCache.count > 200 {
                        self.markdownPlantUMLCache.removeAll()
                    }
                    if let err = result.syntaxError {
                        self.markdownPlantUMLCache[block.contentHash] = (svg: nil, error: "Line \(err.line): \(err.message)")
                    } else {
                        self.markdownPlantUMLCache[block.contentHash] = (svg: result.svgString, error: nil)
                    }
                } catch PlantUMLServiceError.syntaxError(let err) {
                    if self.markdownPlantUMLCache.count > 200 {
                        self.markdownPlantUMLCache.removeAll()
                    }
                    self.markdownPlantUMLCache[block.contentHash] = (svg: nil, error: "Line \(err.line): \(err.message)")
                } catch is CancellationError {
                    return
                } catch {
                    transientErrors[block.contentHash] = error.localizedDescription
                }
            }
            guard let self, !Task.isCancelled, self.documentMode == .markdown, self.sourceCode == targetMarkdown else {
                return
            }
            publish(blocks: blocks, transientErrors: transientErrors, markUncachedPending: false)
        }
    }

    private func scheduleSwaggerPreviewRefresh(debounceNs: UInt64 = 250_000_000) {
        let codeSnapshot = sourceCode
        webPreviewTask?.cancel()
        webPreviewTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: debounceNs)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            let validationError = await Task.detached(priority: .userInitiated) {
                SwaggerValidator.validate(codeSnapshot)
            }.value
            guard let self, !Task.isCancelled, self.documentMode == .swagger else { return }
            if let err = validationError {
                self.isRendering = false
                self.syntaxError = err
            } else {
                self.syntaxError = nil
                self.engineErrorMessage = nil
                self.isRendering = true
                self.webPreviewRevision &+= 1
            }
        }
    }

    private func refreshLineCount() {
        var count = 1
        for byte in sourceCode.utf8 where byte == 0x0A {
            count += 1
        }
        lineCount = count
    }

    public func handleSwaggerRendered(durationMs: Int, endpointCount: Int, title: String?) {
        guard documentMode == .swagger else { return }
        isRendering = false
        syntaxError = nil
        engineErrorMessage = nil
        renderDurationMs = durationMs
        swaggerEndpointCount = endpointCount
        swaggerSpecTitle = title
    }

    public func handleSwaggerError(_ error: DiagramSyntaxError) {
        guard documentMode == .swagger else { return }
        isRendering = false
        syntaxError = error
    }

    public func handleMarkdownRendered(durationMs: Int, wordCount: Int) {
        guard documentMode == .markdown else { return }
        isRendering = false
        syntaxError = nil
        engineErrorMessage = nil
        renderDurationMs = durationMs
        markdownWordCount = wordCount
        refreshMarkdownWalkthroughBlocks()
    }

    func syncActiveBufferDirtyState() {
        if let url = currentFileURL {
            let key = WorkspaceScanner.canonicalPath(for: url)
            if let baseline = currentSavedBaseline, sourceCode == baseline {
                isDirty = false
                unsavedBuffers.removeValue(forKey: key)
            } else {
                isDirty = true
                if previewEditorCanonicalPath == key {
                    previewEditorCanonicalPath = nil
                }
                unsavedBuffers[key] = UnsavedFileBuffer(
                    canonicalPath: key,
                    url: url.standardizedFileURL,
                    content: sourceCode,
                    savedBaseline: currentSavedBaseline
                )
            }
        } else {
            isDirty = (sourceCode != (currentSavedBaseline ?? ""))
        }
    }

    public func resetAllParameters() {
        updateParamsFromInspector(DiagramParameters())
        showTransientStatus("Diagram style parameters reset")
    }

    public func scheduleRender(debounceNs: UInt64 = 120_000_000) {
        renderRevision &+= 1
        let revision = renderRevision
        let codeSnapshot = sourceCode
        let fileURLSnapshot = effectiveRenderDocumentURL

        renderTask?.cancel()
        renderTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: debounceNs)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            await self.executeRender(revision: revision, code: codeSnapshot, fileURL: fileURLSnapshot)
        }
    }

    private func executeRender(revision: UInt64, code: String, fileURL: URL?) async {
        isRendering = true
        engineErrorMessage = nil

        do {
            let result = try await renderService.renderSVG(source: code, documentURL: fileURL)
            guard revision == renderRevision else { return }

            isRendering = false
            renderDurationMs = result.renderDurationMs

            if let err = result.syntaxError {
                syntaxError = err
                rawErrorSVG = result.svgString
            } else {
                syntaxError = nil
                rawErrorSVG = nil
                showRawErrorDiagram = false
                if !result.svgString.isEmpty {
                    lastValidSVG = result.svgString
                    lastValidSourceLineOffset = result.sourceLineOffset
                }
                if result.diagramWidth > 0 && result.diagramHeight > 0 {
                    diagramPixelSize = CGSize(width: result.diagramWidth, height: result.diagramHeight)
                }
            }
        } catch is CancellationError {
            // Superseded by newer edit
        } catch {
            guard revision == renderRevision else { return }
            isRendering = false
            engineErrorMessage = error.localizedDescription
        }
    }

    // MARK: - File & Template Operations

    public func reloadTemplates() {
        templates = templateStore.loadTemplates()
    }

    public func newDocument() {
        let defaultTemplate = templates.first ?? TemplateStore.factoryBuiltIns[0]
        createFromTemplate(defaultTemplate)
    }

    public func createFromTemplate(_ template: DiagramTemplate) {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        suggestedUntitledStem = template.kind.suggestedFileStem
        loadFreshContent(
            template.code,
            url: nil,
            savedBaseline: template.code,
            dirty: false,
            preferredMode: template.kind.documentMode
        )
        if documentMode == .markdown && !isTextVisible {
            isTextVisible = true
            markdownSessionTextVisible = true
        } else if !isTextVisible && !isDiagramVisible {
            if documentMode == .bpmn || documentMode == .whiteboard {
                isDiagramVisible = true
            } else {
                isTextVisible = true
            }
        }
        let statusNoun = (documentMode == .markdown || documentMode == .whiteboard) ? "" : " diagram"
        showTransientStatus("New \(template.name)\(statusNoun)")
    }

    public func createBlankDiagram() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = TemplateStore.blankTemplateCode
        suggestedUntitledStem = "diagram"
        loadFreshContent(code, url: nil, savedBaseline: code, dirty: false)
        if !isTextVisible && !isDiagramVisible {
            isTextVisible = true
        }
        showTransientStatus("New blank diagram")
    }

    public func createBlankBPMNDiagram() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = TemplateStore.blankBPMNTemplateCode
        suggestedUntitledStem = "bpmn-process"
        loadFreshContent(code, url: nil, savedBaseline: code, dirty: false)
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        showTransientStatus("New blank BPMN 2.0 diagram")
    }

    public func createBlankWhiteboardDiagram() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = WhiteboardSupport.blankWhiteboardXML
        suggestedUntitledStem = "whiteboard"
        loadFreshContent(code, url: nil, savedBaseline: code, dirty: false)
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        showTransientStatus("New blank whiteboard (.drawio)")
    }

    public func createBlankSQLDDLDiagram() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = SQLDDLSupport.blankSQLDDL
        suggestedUntitledStem = "schema"
        sqlDDLSyntax = .sql
        sqlDDLDialect = .postgresql
        loadFreshContent(code, url: nil, savedBaseline: code, dirty: false, preferredMode: .sqlDDL)
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        showTransientStatus("New SQL DDL schema (.sql)")
    }

    public func createBlankDBMLDiagram() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = SQLDDLSupport.blankDBML
        suggestedUntitledStem = "schema"
        sqlDDLSyntax = .dbml
        sqlDDLDialect = .postgresql
        loadFreshContent(code, url: nil, savedBaseline: code, dirty: false, preferredMode: .sqlDDL)
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        showTransientStatus("New DBML schema (.dbml)")
    }

    public func createBlankMarkdownDocument() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = TemplateStore.blankMarkdownTemplateCode
        suggestedUntitledStem = "document"
        loadFreshContent(code, url: nil, savedBaseline: code, dirty: false, preferredMode: .markdown)
        if !isTextVisible && !isDiagramVisible {
            isTextVisible = true
        }
        showTransientStatus("New blank Markdown document")
    }

    public func loadTemplate(_ template: StarterTemplate) {
        let converted = DiagramTemplate(
            id: template.id,
            name: template.name,
            kind: DiagramKind(rawValue: template.subtitle) ?? .custom,
            code: template.code,
            isBuiltIn: true
        )
        createFromTemplate(converted)
    }

    public func openTemplateManager(selecting id: String? = nil) {
        reloadTemplates()
        templateManagerInitialSelectionID = id ?? templates.first?.id
        isTemplateManagerPresented = true
    }

    public func createNewTemplateInManager(fromCurrentEditor: Bool = false) {
        let name = fromCurrentEditor ? "\(documentBaseName) Template" : "Custom Template"
        let code = fromCurrentEditor ? sourceCode : TemplateStore.blankTemplateCode
        let kind: DiagramKind = {
            guard fromCurrentEditor else { return .custom }
            switch documentMode {
            case .bpmn: return .bpmn
            case .mermaid: return .mermaid
            case .likeC4: return .likeC4
            case .whiteboard: return .whiteboard
            case .sqlDDL: return sqlDDLSyntax == .dbml ? .dbml : .sqlDDL
            case .markdown: return .markdown
            case .jsonData: return jsonDataFlavor == .http ? .httpRequest : .jsonData
            default: return .custom
            }
        }()
        let created = templateStore.createCustomTemplate(name: name, kind: kind, code: code)
        reloadTemplates()
        openTemplateManager(selecting: created.id)
    }

    public func updateTemplate(_ template: DiagramTemplate) {
        templateStore.saveTemplate(template)
        reloadTemplates()
    }

    @discardableResult
    public func resetBuiltInTemplate(id: String) -> DiagramTemplate? {
        let restored = templateStore.resetBuiltInTemplate(id: id)
        reloadTemplates()
        if let restored {
            showTransientStatus("Reset \"\(restored.name)\" template to default")
        }
        return restored
    }

    public func deleteCustomTemplate(id: String) {
        templateStore.deleteCustomTemplate(id: id)
        reloadTemplates()
    }

    public func openDocumentPanel() {
        guard confirmDiscardUntitledIfDirty() else { return }

        let panel = NSOpenPanel()
        panel.title = "Open Diagram File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = allowedDiagramOpenTypes()
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL

        if panel.runModal() == .OK, let url = panel.url {
            openFile(at: url)
        }
    }

    public func openFile(at url: URL, historyBehavior: NavigationHistoryBehavior = .clear, asPreview: Bool = false) {
        markdownFormatTrigger = nil
        editorUtilityTrigger = nil
        insertTextTrigger = nil
        if historyBehavior == .clear {
            clearNavigationHistory()
        } else {
            callActivityNavigationError = nil
        }
        syncActiveBufferDirtyState()
        let standardized = url.standardizedFileURL
        let key = WorkspaceScanner.canonicalPath(for: standardized)

        if let buffered = unsavedBuffers[key] {
            let diskBaseline = buffered.savedBaseline ?? (try? String(contentsOf: standardized, encoding: .utf8))
            NSDocumentController.shared.noteNewRecentDocumentURL(standardized)
            loadFreshContent(buffered.content, url: standardized, savedBaseline: diskBaseline, dirty: true, asPreview: false)
            expandAncestorsIfInsideWorkspace(for: standardized)
            showTransientStatus("Opened \(standardized.lastPathComponent) (unsaved edits)")
            return
        }

        do {
            let content = try String(contentsOf: standardized, encoding: .utf8)
            NSDocumentController.shared.noteNewRecentDocumentURL(standardized)
            loadFreshContent(content, url: standardized, savedBaseline: content, dirty: false, asPreview: asPreview)
            expandAncestorsIfInsideWorkspace(for: standardized)
            showTransientStatus("Opened \(standardized.lastPathComponent)")
        } catch {
            presentErrorAlert(title: "Could Not Open File", message: error.localizedDescription)
        }
    }

    @discardableResult
    public func saveDocument() -> Bool {
        if let url = currentFileURL {
            let saved = writeContent(to: url)
            if saved && workspaceFolderURL != nil {
                runWorkspaceLint(silent: true)
            }
            return saved
        }
        return saveDocumentAs()
    }

    @discardableResult
    public func saveDocumentAs() -> Bool {
        let panel = NSSavePanel()
        switch documentMode {
        case .bpmn: panel.title = "Save BPMN 2.0 File"
        case .whiteboard: panel.title = "Save Whiteboard File"
        case .mermaid: panel.title = "Save Mermaid Diagram"
        case .likeC4: panel.title = "Save LikeC4 Architecture"
        case .sqlDDL: panel.title = sqlDDLSyntax == .dbml ? "Save DBML Schema File" : "Save SQL DDL File"
        case .markdown: panel.title = "Save Markdown File"
        case .swagger: panel.title = "Save Swagger / OpenAPI File"
        case .jsonData: panel.title = "Save \(jsonDataFlavor.displayName) File"
        case .plantUML: panel.title = "Save PlantUML File"
        }
        panel.canCreateDirectories = true
        panel.allowedContentTypes = allowedSaveTypes(for: documentMode)
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        let defaultExt: String
        switch documentMode {
        case .bpmn: defaultExt = "bpmn"
        case .whiteboard: defaultExt = "drawio"
        case .mermaid: defaultExt = "mmd"
        case .likeC4: defaultExt = "c4"
        case .sqlDDL: defaultExt = sqlDDLSyntax.fileExtension
        case .markdown: defaultExt = "md"
        case .swagger: defaultExt = "json"
        case .jsonData: defaultExt = jsonDataFlavor.defaultExtension
        case .plantUML: defaultExt = "puml"
        }
        panel.nameFieldStringValue = currentFileURL?.lastPathComponent ?? "\(documentBaseName).\(defaultExt)"

        if panel.runModal() == .OK, let url = panel.url {
            return writeContent(to: url)
        }
        return false
    }

    @discardableResult
    public func saveBuffer(forCanonicalPath canonicalPath: String) -> Bool {
        if canonicalPath == activeCanonicalFilePath {
            return saveDocument()
        }
        guard let buffer = unsavedBuffers[canonicalPath] else {
            return true
        }
        do {
            try buffer.content.write(to: buffer.url, atomically: true, encoding: .utf8)
            unsavedBuffers.removeValue(forKey: canonicalPath)
            NSDocumentController.shared.noteNewRecentDocumentURL(buffer.url)
            if workspaceFolderURL != nil {
                refreshWorkspaceTree(silent: true)
                runWorkspaceLint(silent: true)
            } else {
                refreshGitStatus()
            }
            showTransientStatus("Saved \(buffer.url.lastPathComponent)")
            return true
        } catch {
            presentErrorAlert(title: "Could Not Save File", message: error.localizedDescription)
            return false
        }
    }

    @discardableResult
    public func saveAllDocuments() -> Bool {
        syncActiveBufferDirtyState()

        if currentFileURL == nil && isDirty {
            guard saveDocumentAs() else { return false }
        }

        let pending = unsavedBuffers.values.sorted {
            $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
        }
        guard !pending.isEmpty else {
            showTransientStatus("All files already saved")
            return true
        }

        for buffer in pending {
            do {
                try buffer.content.write(to: buffer.url, atomically: true, encoding: .utf8)
                unsavedBuffers.removeValue(forKey: buffer.canonicalPath)
                NSDocumentController.shared.noteNewRecentDocumentURL(buffer.url)
                if buffer.canonicalPath == activeCanonicalFilePath {
                    currentSavedBaseline = sourceCode
                    isDirty = false
                }
            } catch {
                presentErrorAlert(title: "Could Not Save \(buffer.url.lastPathComponent)", message: error.localizedDescription)
                return false
            }
        }

        if workspaceFolderURL != nil {
            refreshWorkspaceTree(silent: true)
        }
        showTransientStatus("Saved \(pending.count) file\(pending.count == 1 ? "" : "s")")
        return true
    }

    public func discardUnsavedChanges(for node: FileTreeNode) {
        guard unsavedBuffers[node.id] != nil else { return }

        let alert = NSAlert()
        alert.messageText = "Discard unsaved changes in \"\(node.name)\"?"
        alert.informativeText = "Your unsaved edits in \(node.name) will revert to the last saved version on disk."
        alert.addButton(withTitle: "Discard Changes")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        unsavedBuffers.removeValue(forKey: node.id)
        if node.id == activeCanonicalFilePath {
            do {
                let diskContent = try String(contentsOf: node.url, encoding: .utf8)
                loadFreshContent(diskContent, url: node.url, savedBaseline: diskContent, dirty: false)
            } catch {
                presentErrorAlert(title: "Could Not Reload File", message: error.localizedDescription)
                return
            }
        }
        showTransientStatus("Discarded changes in \(node.name)")
    }

    func clearUnsavedBuffer(forCanonicalPath canonicalPath: String) {
        unsavedBuffers.removeValue(forKey: canonicalPath)
        if canonicalPath == activeCanonicalFilePath {
            isDirty = false
        }
    }

    private func writeContent(to url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        let key = WorkspaceScanner.canonicalPath(for: standardized)
        do {
            try sourceCode.write(to: standardized, atomically: true, encoding: .utf8)
            currentFileURL = standardized
            currentSavedBaseline = sourceCode
            isDirty = false
            unsavedBuffers.removeValue(forKey: key)
            registerOpenEditor(standardized)
            NSDocumentController.shared.noteNewRecentDocumentURL(standardized)
            expandAncestorsIfInsideWorkspace(for: standardized)
            if workspaceFolderURL != nil {
                refreshWorkspaceTree(silent: true)
            }
            refreshActiveFileGitHistory()
            showTransientStatus("Saved \(standardized.lastPathComponent)")
            return true
        } catch {
            presentErrorAlert(title: "Could Not Save File", message: error.localizedDescription)
            return false
        }
    }

    // MARK: - Workspace Folder Explorer

    @discardableResult
    public func restoreLastWorkspaceIfAvailable() -> Bool {
        guard let savedPath = userDefaults.string(forKey: Self.lastWorkspaceFolderDefaultsKey),
              !savedPath.isEmpty else {
            return false
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: savedPath, isDirectory: &isDir), isDir.boolValue else {
            userDefaults.removeObject(forKey: Self.lastWorkspaceFolderDefaultsKey)
            userDefaults.removeObject(forKey: Self.lastExpandedFoldersDefaultsKey)
            return false
        }
        let folderURL = URL(fileURLWithPath: savedPath, isDirectory: true)
        openFolder(at: folderURL, autoSelectFirstDiagramIfCleanUntitled: false, restoreSavedExpansion: true)
        return true
    }

    public func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Workspace Folder"
        panel.message = "Choose a folder to browse PlantUML diagrams and project files"
        panel.prompt = "Open Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = workspaceFolderURL ?? currentFileURL?.deletingLastPathComponent()

        if panel.runModal() == .OK, let url = panel.url {
            openFolder(at: url, autoSelectFirstDiagramIfCleanUntitled: false)
        }
    }

    public func openFolder(
        at url: URL,
        autoSelectFirstDiagramIfCleanUntitled: Bool = true,
        restoreSavedExpansion: Bool = false
    ) {
        let standardizedURL = url.standardizedFileURL
        if workspaceFolderURL.map(WorkspaceScanner.canonicalPath(for:)) != WorkspaceScanner.canonicalPath(for: standardizedURL) {
            clearNavigationHistory()
        }
        workspaceFolderURL = standardizedURL
        isSidebarVisible = true
        sidebarSearchQuery = ""

        userDefaults.set(standardizedURL.path, forKey: Self.lastWorkspaceFolderDefaultsKey)
        if shouldPersistPreferences {
            RecentWorkspacesStore.record(url: standardizedURL, userDefaults: userDefaults)
            recentWorkspaces = RecentWorkspacesStore.load(userDefaults: userDefaults)
        }

        let savedExpandedArray = restoreSavedExpansion
            ? (userDefaults.object(forKey: Self.lastExpandedFoldersDefaultsKey) as? [String])
            : nil
        if !restoreSavedExpansion {
            expandedFolderPaths.removeAll()
            userDefaults.removeObject(forKey: Self.lastExpandedFoldersDefaultsKey)
        } else if let savedExpandedArray {
            expandedFolderPaths = Set(savedExpandedArray)
        } else {
            expandedFolderPaths.removeAll()
        }

        NSDocumentController.shared.noteNewRecentDocumentURL(standardizedURL)
        startWatchingFolder(standardizedURL)
        reloadWorkbenchMetadata()
        refreshGitStatus()

        workspaceScanTask?.cancel()
        isScanningWorkspace = true

        workspaceScanTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                WorkspaceScanner.scan(rootURL: standardizedURL)
            }.value
            guard let self, !Task.isCancelled else { return }

            self.workspaceScanResult = scan
            self.isScanningWorkspace = false

            if savedExpandedArray == nil {
                // Expand top-level directories for compact folders so nested diagrams appear immediately.
                let topLevelDirs = scan.rootNode.children.filter { $0.isDirectory }
                if topLevelDirs.count <= 8 {
                    for dir in topLevelDirs {
                        self.expandedFolderPaths.insert(dir.id)
                    }
                }
            }

            if let currentURL = self.currentFileURL {
                self.expandAncestorsIfInsideWorkspace(for: currentURL)
            } else if autoSelectFirstDiagramIfCleanUntitled, !self.isDirty,
                      let firstPUML = WorkspaceScanner.firstPlantUMLFile(in: scan.rootNode) {
                self.expandAncestorsIfInsideWorkspace(for: firstPUML.url)
                self.openFile(at: firstPUML.url)
            }

            self.persistExpandedFolders()
            self.runWorkspaceLint(silent: true)
            self.showTransientStatus("Opened folder \(standardizedURL.lastPathComponent) (\(scan.plantUMLFiles) PlantUML files)")
        }
    }

    public func refreshWorkspaceTree(silent: Bool = false, runLint: Bool = true) {
        guard let rootURL = workspaceFolderURL else { return }
        if !silent {
            refreshGitStatus()
        }
        workspaceScanTask?.cancel()
        isScanningWorkspace = true

        workspaceScanTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                WorkspaceScanner.scan(rootURL: rootURL)
            }.value
            guard let self, !Task.isCancelled else { return }

            self.workspaceScanResult = scan
            self.isScanningWorkspace = false
            if runLint {
                self.runWorkspaceLint(silent: true)
            }
            self.refreshLocalReferencesGraph()
            if !silent {
                self.showTransientStatus("Refreshed \(rootURL.lastPathComponent) (\(scan.plantUMLFiles) diagrams)")
            }
        }
    }

    public func closeWorkspaceFolder() {
        guard confirmDiscardIfDirty() else { return }
        stopWatchingFolder()
        workspaceScanTask?.cancel()
        clearNavigationHistory()
        clearGitState()
        previewEditorCanonicalPath = nil
        openEditorURLs.removeAll()
        clearToWelcomePage()
        workspaceFolderURL = nil
        workspaceScanResult = nil
        workspaceLintReport = nil
        cachedImpactGraph = nil
        impactGraphTask?.cancel()
        isLintingWorkspace = false
        reloadWorkbenchMetadata()
        expandedFolderPaths.removeAll()
        sidebarSearchQuery = ""
        isScanningWorkspace = false
        userDefaults.removeObject(forKey: Self.lastWorkspaceFolderDefaultsKey)
        userDefaults.removeObject(forKey: Self.lastExpandedFoldersDefaultsKey)
        showTransientStatus("Closed workspace folder")
    }

    public func toggleFolderExpansion(_ node: FileTreeNode) {
        guard node.isDirectory else { return }
        if expandedFolderPaths.contains(node.id) {
            expandedFolderPaths.remove(node.id)
        } else {
            expandedFolderPaths.insert(node.id)
        }
        persistExpandedFolders()
    }

    public func collapseAllFolders() {
        expandedFolderPaths.removeAll()
        persistExpandedFolders()
    }

    public func openQuickOpen() {
        isQuickOpenPresented = true
    }

    public func expandAllFolders() {
        guard let scan = workspaceScanResult else { return }
        expandedFolderPaths = WorkspaceScanner.allDirectoryPaths(in: scan.rootNode)
        persistExpandedFolders()
        showTransientStatus("Expanded all folders")
    }

    public func locateActiveFileInSidebar() {
        isSidebarVisible = true
        guard let fileURL = currentFileURL else {
            showTransientStatus("Save file to locate it in Explorer")
            return
        }
        let canonical = WorkspaceScanner.canonicalPath(for: fileURL)
        if !sidebarSearchQuery.isEmpty {
            sidebarSearchQuery = ""
        }
        if explorerFileTypeFilter != .all,
           let scan = workspaceScanResult,
           let node = findNode(withCanonicalID: canonical, in: scan.rootNode),
           !explorerFileTypeFilter.matches(node) {
            explorerFileTypeFilter = .all
        }
        expandAncestorsIfInsideWorkspace(for: fileURL)
        focusedTreeEntryID = canonical
        sidebarScrollToEntryRequest = (canonical, UUID())
    }

    public func focusBreadcrumbSegment(_ segment: PathBreadcrumbSegment) {
        isSidebarVisible = true
        if segment.isActiveFile {
            locateActiveFileInSidebar()
            return
        }
        if !sidebarSearchQuery.isEmpty {
            sidebarSearchQuery = ""
        }
        if let rootURL = workspaceFolderURL {
            let rootCanonical = WorkspaceScanner.canonicalPath(for: rootURL)
            if segment.id != rootCanonical {
                expandAncestorsIfInsideWorkspace(for: segment.url)
                expandedFolderPaths.insert(segment.id)
                persistExpandedFolders()
            }
        }
        focusedTreeEntryID = segment.id
        sidebarScrollToEntryRequest = (segment.id, UUID())
    }

    public func moveTreeSelection(delta: Int) {
        let entries = visibleWorkspaceEntries
        guard !entries.isEmpty else { return }

        let currentIndex: Int?
        if let focused = focusedTreeEntryID, let idx = entries.firstIndex(where: { $0.id == focused }) {
            currentIndex = idx
        } else if let active = activeCanonicalFilePath, let idx = entries.firstIndex(where: { $0.id == active }) {
            currentIndex = idx
        } else {
            currentIndex = nil
        }

        let targetIndex: Int
        if let idx = currentIndex {
            targetIndex = max(0, min(entries.count - 1, idx + delta))
        } else {
            targetIndex = delta >= 0 ? 0 : (entries.count - 1)
        }

        let target = entries[targetIndex]
        focusedTreeEntryID = target.id
        sidebarScrollToEntryRequest = (target.id, UUID())
    }

    public func expandOrDescendFocusedTreeEntry() {
        let entries = visibleWorkspaceEntries
        guard let focused = focusedTreeEntryID ?? activeCanonicalFilePath,
              let idx = entries.firstIndex(where: { $0.id == focused }) else {
            moveTreeSelection(delta: 0)
            return
        }
        let entry = entries[idx]
        if entry.node.isDirectory {
            if !entry.isExpanded {
                toggleFolderExpansion(entry.node)
            } else if idx + 1 < entries.count && entries[idx + 1].depth > entry.depth {
                let child = entries[idx + 1]
                focusedTreeEntryID = child.id
                sidebarScrollToEntryRequest = (child.id, UUID())
            }
        } else {
            selectTreeNode(entry.node)
        }
    }

    public func collapseOrAscendFocusedTreeEntry() {
        let entries = visibleWorkspaceEntries
        guard let focused = focusedTreeEntryID ?? activeCanonicalFilePath,
              let idx = entries.firstIndex(where: { $0.id == focused }) else {
            return
        }
        let entry = entries[idx]
        if entry.node.isDirectory && entry.isExpanded {
            toggleFolderExpansion(entry.node)
            return
        }
        if entry.depth > 0 {
            for parentIdx in stride(from: idx - 1, through: 0, by: -1) {
                if entries[parentIdx].depth < entry.depth {
                    let parent = entries[parentIdx]
                    focusedTreeEntryID = parent.id
                    sidebarScrollToEntryRequest = (parent.id, UUID())
                    return
                }
            }
        }
    }

    public func activateFocusedTreeEntry() {
        let entries = visibleWorkspaceEntries
        guard let focused = focusedTreeEntryID,
              let entry = entries.first(where: { $0.id == focused }) else {
            return
        }
        selectTreeNode(entry.node)
    }

    private func findNode(withCanonicalID id: String, in root: FileTreeNode) -> FileTreeNode? {
        if root.id == id { return root }
        for child in root.children {
            if let match = findNode(withCanonicalID: id, in: child) {
                return match
            }
        }
        return nil
    }

    // MARK: - File & Folder Management

    private enum FilesystemOperationError: LocalizedError {
        case invalidName(String)
        case alreadyExists(String)

        var errorDescription: String? {
            switch self {
            case .invalidName(let msg): return msg
            case .alreadyExists(let name): return "An item named “\(name)” already exists in this folder."
            }
        }
    }

    private func validateFilesystemName(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "." || trimmed == ".." {
            throw FilesystemOperationError.invalidName("Name cannot be empty, '.', or '..'.")
        }
        if trimmed.contains("/") || trimmed.contains(":") {
            throw FilesystemOperationError.invalidName("Name cannot contain '/' or ':'.")
        }
        return trimmed
    }

    @discardableResult
    public func createFolder(named rawName: String, inside parentDirectory: URL) throws -> URL {
        let cleanName = try validateFilesystemName(rawName)
        let destURL = parentDirectory.appendingPathComponent(cleanName, isDirectory: true).standardizedFileURL
        if FileManager.default.fileExists(atPath: destURL.path) {
            throw FilesystemOperationError.alreadyExists(cleanName)
        }
        try FileManager.default.createDirectory(at: destURL, withIntermediateDirectories: false)
        expandAncestorsIfInsideWorkspace(for: destURL)
        expandedFolderPaths.insert(WorkspaceScanner.canonicalPath(for: parentDirectory))
        persistExpandedFolders()
        refreshWorkspaceTree(silent: true)
        let destCanonical = WorkspaceScanner.canonicalPath(for: destURL)
        focusedTreeEntryID = destCanonical
        sidebarScrollToEntryRequest = (destCanonical, UUID())
        showTransientStatus("Created folder \(cleanName)")
        return destURL
    }

    @discardableResult
    public func renameItem(at sourceURL: URL, to rawNewName: String) throws -> URL {
        let cleanName = try validateFilesystemName(rawNewName)
        let standardizedSource = sourceURL.standardizedFileURL
        let destURL = standardizedSource.deletingLastPathComponent().appendingPathComponent(cleanName).standardizedFileURL

        if destURL.path == standardizedSource.path {
            return standardizedSource
        }

        let oldCanonical = WorkspaceScanner.canonicalPath(for: standardizedSource)
        let oldPrefix = oldCanonical.hasSuffix("/") ? oldCanonical : oldCanonical + "/"

        let isCaseOnlyRename = standardizedSource.path.caseInsensitiveCompare(destURL.path) == .orderedSame
        if !isCaseOnlyRename && FileManager.default.fileExists(atPath: destURL.path) {
            throw FilesystemOperationError.alreadyExists(cleanName)
        }

        try FileManager.default.moveItem(at: standardizedSource, to: destURL)
        let newCanonical = WorkspaceScanner.canonicalPath(for: destURL)

        // Migrate unsaved buffers for exact file or any files inside a renamed folder
        var updatedBuffers: [String: UnsavedFileBuffer] = [:]
        for (key, buf) in unsavedBuffers {
            if key == oldCanonical {
                updatedBuffers[newCanonical] = UnsavedFileBuffer(
                    canonicalPath: newCanonical,
                    url: destURL,
                    content: buf.content,
                    savedBaseline: buf.savedBaseline
                )
            } else if key.hasPrefix(oldPrefix) {
                let suffix = String(key.dropFirst(oldPrefix.count))
                let migratedURL = destURL.appendingPathComponent(suffix).standardizedFileURL
                let migratedKey = WorkspaceScanner.canonicalPath(for: migratedURL)
                updatedBuffers[migratedKey] = UnsavedFileBuffer(
                    canonicalPath: migratedKey,
                    url: migratedURL,
                    content: buf.content,
                    savedBaseline: buf.savedBaseline
                )
            } else {
                updatedBuffers[key] = buf
            }
        }
        unsavedBuffers = updatedBuffers

        // Migrate expanded folder paths
        var updatedExpanded: Set<String> = []
        for path in expandedFolderPaths {
            if path == oldCanonical {
                updatedExpanded.insert(newCanonical)
            } else if path.hasPrefix(oldPrefix) {
                let suffix = String(path.dropFirst(oldPrefix.count))
                updatedExpanded.insert(WorkspaceScanner.canonicalPath(for: destURL.appendingPathComponent(suffix)))
            } else {
                updatedExpanded.insert(path)
            }
        }
        expandedFolderPaths = updatedExpanded
        persistExpandedFolders()

        // Migrate navigation history entries for renamed file or folder
        navigationBackStack = navigationBackStack.map {
            Self.migratedNavigationEntry($0, oldCanonical: oldCanonical, oldPrefix: oldPrefix, destURL: destURL, newCanonical: newCanonical)
        }
        navigationForwardStack = navigationForwardStack.map {
            Self.migratedNavigationEntry($0, oldCanonical: oldCanonical, oldPrefix: oldPrefix, destURL: destURL, newCanonical: newCanonical)
        }

        // Migrate active document URL & mode if renamed directly or via ancestor folder
        if let activeCanonical = activeCanonicalFilePath {
            if activeCanonical == oldCanonical {
                let prevMode = documentMode
                currentFileURL = destURL
                let nextMode = BPMNSupport.detectMode(for: destURL, content: sourceCode)
                if nextMode != prevMode {
                    applyPaneVisibility(from: prevMode, to: nextMode)
                    documentMode = nextMode
                    if nextMode == .bpmn {
                        if let err = BPMNXMLValidator.validate(sourceCode) {
                            syntaxError = err
                        } else {
                            syntaxError = nil
                            bpmnCanvasXML = sourceCode
                            bpmnImportRevision &+= 1
                        }
                    } else {
                        params = DiagramParamsSyncEngine.parse(from: sourceCode)
                        scheduleRender(debounceNs: 10_000_000)
                    }
                }
            } else if activeCanonical.hasPrefix(oldPrefix) {
                let suffix = String(activeCanonical.dropFirst(oldPrefix.count))
                currentFileURL = destURL.appendingPathComponent(suffix).standardizedFileURL
            }
        }

        refreshWorkspaceTree(silent: true)
        focusedTreeEntryID = newCanonical
        sidebarScrollToEntryRequest = (newCanonical, UUID())
        showTransientStatus("Renamed to \(cleanName)")
        return destURL
    }

    @discardableResult
    public func trashItem(at url: URL) throws -> URL? {
        let standardized = url.standardizedFileURL
        let targetCanonical = WorkspaceScanner.canonicalPath(for: standardized)
        let targetPrefix = targetCanonical.hasSuffix("/") ? targetCanonical : targetCanonical + "/"

        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: standardized, resultingItemURL: &resultingURL)

        unsavedBuffers = unsavedBuffers.filter { key, _ in
            key != targetCanonical && !key.hasPrefix(targetPrefix)
        }
        expandedFolderPaths = Set(expandedFolderPaths.filter { path in
            path != targetCanonical && !path.hasPrefix(targetPrefix)
        })
        persistExpandedFolders()

        if let activeCanonical = activeCanonicalFilePath,
           activeCanonical == targetCanonical || activeCanonical.hasPrefix(targetPrefix) {
            currentFileURL = nil
            currentSavedBaseline = nil
            isDirty = false
        }

        if focusedTreeEntryID == targetCanonical {
            focusedTreeEntryID = nil
        }

        refreshWorkspaceTree(silent: true)
        showTransientStatus("Moved \(standardized.lastPathComponent) to Trash")
        return resultingURL as URL?
    }

    public func promptNewFolder(in parentDirectory: URL? = nil) {
        guard let targetDir = parentDirectory ?? workspaceFolderURL ?? currentFileURL?.deletingLastPathComponent() else {
            return
        }
        let alert = NSAlert()
        alert.messageText = "New Folder"
        alert.informativeText = "Create a subfolder inside “\(targetDir.lastPathComponent)”:"
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = "new-folder"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try createFolder(named: field.stringValue, inside: targetDir)
        } catch {
            presentErrorAlert(title: "Could Not Create Folder", message: error.localizedDescription)
        }
    }

    public func promptRenameNode(_ node: FileTreeNode) {
        let alert = NSAlert()
        alert.messageText = node.isDirectory ? "Rename Folder" : "Rename File"
        alert.informativeText = "Enter a new name for “\(node.name)”:"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = node.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        if !node.isDirectory, let dotIdx = node.name.lastIndex(of: "."), dotIdx > node.name.startIndex {
            let stemLen = node.name.distance(from: node.name.startIndex, to: dotIdx)
            DispatchQueue.main.async {
                field.currentEditor()?.selectedRange = NSRange(location: 0, length: stemLen)
            }
        }

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try renameItem(at: node.url, to: field.stringValue)
        } catch {
            presentErrorAlert(title: "Rename Failed", message: error.localizedDescription)
        }
    }

    public func promptDeleteNode(_ node: FileTreeNode) {
        let targetCanonical = node.id
        let targetPrefix = targetCanonical.hasSuffix("/") ? targetCanonical : targetCanonical + "/"
        let hasUnsavedInside = unsavedBuffers.keys.contains { $0 == targetCanonical || $0.hasPrefix(targetPrefix) }

        let alert = NSAlert()
        alert.messageText = "Move “\(node.name)” to Trash?"
        if hasUnsavedInside {
            alert.informativeText = "This \(node.isDirectory ? "folder contains" : "file has") unsaved edits that will be discarded when moved to Trash."
        } else {
            alert.informativeText = node.isDirectory
                ? "The folder and all of its contents will be moved to the macOS Trash."
                : "The file will be moved to the macOS Trash."
        }
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try trashItem(at: node.url)
        } catch {
            presentErrorAlert(title: "Could Not Move to Trash", message: error.localizedDescription)
        }
    }

    public func selectTreeNode(_ node: FileTreeNode) {
        if node.isDirectory {
            toggleFolderExpansion(node)
            return
        }

        if WorkspaceScanner.canonicalPath(for: node.url) == activeCanonicalFilePath {
            if !isTextVisible && !isDiagramVisible {
                isDiagramVisible = true
            }
            return
        }

        guard node.isEditableText else {
            showTransientStatus("Double-click or right-click \(node.name) to open in default app")
            return
        }

        let size = (try? node.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let maxBytes = (node.kind == .swagger || node.url.pathExtension.lowercased() == "json") ? 30_000_000 : 2_000_000
        if size > maxBytes {
            let limitMB = maxBytes / 1_000_000
            presentErrorAlert(
                title: "File Too Large",
                message: "Files larger than \(limitMB) MB cannot be opened in the editor."
            )
            return
        }

        guard confirmDiscardUntitledIfDirty() else { return }
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        openFile(at: node.url, asPreview: true)
    }

    public func openTreeNodePinned(_ node: FileTreeNode) {
        if node.isDirectory {
            toggleFolderExpansion(node)
            return
        }
        guard node.isEditableText else {
            openNodeInDefaultApp(node)
            return
        }
        let size = (try? node.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let maxBytes = (node.kind == .swagger || node.url.pathExtension.lowercased() == "json") ? 30_000_000 : 2_000_000
        guard size <= maxBytes else {
            let limitMB = maxBytes / 1_000_000
            presentErrorAlert(
                title: "File Too Large",
                message: "Files larger than \(limitMB) MB cannot be opened in the editor."
            )
            return
        }
        guard confirmDiscardUntitledIfDirty() else { return }
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        openFile(at: node.url, asPreview: false)
    }

    public func openNodeInDefaultApp(_ node: FileTreeNode) {
        NSWorkspace.shared.open(node.url)
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func createNewDiagramInFolder(targetDirectory: URL? = nil, template: DiagramTemplate? = nil) {
        guard confirmDiscardUntitledIfDirty() else { return }

        let chosenTemplate = template ?? templates.first ?? TemplateStore.factoryBuiltIns[0]
        let baseDir = targetDirectory ?? workspaceFolderURL ?? currentFileURL?.deletingLastPathComponent()
        let panel = NSSavePanel()
        panel.title = template == nil ? "New File in Folder" : "New \(chosenTemplate.name) File"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = template == nil
            ? allowedCreatableFileTypes()
            : allowedSaveTypes(for: chosenTemplate.kind.documentMode)
        panel.directoryURL = baseDir
        panel.nameFieldStringValue = uniqueDefaultFileName(
            stem: chosenTemplate.kind.suggestedFileStem,
            fileExtension: chosenTemplate.kind.fileExtension,
            in: baseDir
        )

        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        syncActiveBufferDirtyState()
        let standardized = destURL.standardizedFileURL
        let initialContent: String
        if template == nil {
            let ext = standardized.pathExtension.lowercased()
            if WorkspaceScanner.markdownExtensions.contains(ext) {
                initialContent = TemplateStore.blankMarkdownTemplateCode
            } else if WorkspaceScanner.bpmnExtensions.contains(ext) {
                initialContent = TemplateStore.blankBPMNTemplateCode
            } else if WorkspaceScanner.whiteboardExtensions.contains(ext) {
                initialContent = WhiteboardSupport.blankWhiteboardXML
            } else if ext == "dbml" {
                initialContent = SQLDDLSupport.blankDBML
            } else if WorkspaceScanner.sqlDDLExtensions.contains(ext) {
                initialContent = SQLDDLSupport.blankSQLDDL
            } else if ext == "http" || ext == "rest" {
                initialContent = JSONDataSupport.starterHTTPRequests
            } else if JSONDataSupport.allExtensions.contains(ext) {
                initialContent = JSONDataSupport.blankJSON
            } else {
                initialContent = chosenTemplate.code
            }
        } else {
            initialContent = chosenTemplate.code
        }

        do {
            try initialContent.write(to: standardized, atomically: true, encoding: .utf8)
            NSDocumentController.shared.noteNewRecentDocumentURL(standardized)
            loadFreshContent(initialContent, url: standardized, savedBaseline: initialContent, dirty: false)
            if documentMode == .plantUML {
                isTextVisible = true
                plantUMLSessionTextVisible = true
            } else if documentMode == .markdown {
                isTextVisible = true
                markdownSessionTextVisible = true
            } else if !isTextVisible && !isDiagramVisible {
                isDiagramVisible = true
            }
            expandAncestorsIfInsideWorkspace(for: standardized)
            if workspaceFolderURL != nil {
                refreshWorkspaceTree(silent: true)
            }
            showTransientStatus("Created \(standardized.lastPathComponent)")
        } catch {
            presentErrorAlert(title: "Could Not Create File", message: error.localizedDescription)
        }
    }

    public func createNewBlankFileInFolder(targetDirectory: URL? = nil, kind: DiagramKind) {
        let code: String
        switch kind {
        case .bpmn: code = TemplateStore.blankBPMNTemplateCode
        case .mermaid: code = MermaidSupport.blankFlowchart
        case .likeC4: code = LikeC4Support.blankModel
        case .whiteboard: code = WhiteboardSupport.blankWhiteboardXML
        case .sqlDDL: code = SQLDDLSupport.blankSQLDDL
        case .dbml: code = SQLDDLSupport.blankDBML
        case .markdown: code = TemplateStore.blankMarkdownTemplateCode
        case .jsonData: code = JSONDataSupport.blankJSON
        case .httpRequest: code = JSONDataSupport.starterHTTPRequests
        default: code = TemplateStore.blankTemplateCode
        }
        let blankTemplate = DiagramTemplate(
            id: "blank-\(kind.rawValue)",
            name: "Blank \(kind.rawValue)",
            kind: kind,
            code: code,
            isBuiltIn: false
        )
        createNewDiagramInFolder(targetDirectory: targetDirectory, template: blankTemplate)
    }

    private func uniqueDefaultFileName(stem: String, fileExtension: String = "puml", in directory: URL?) -> String {
        guard let directory else { return "\(stem).\(fileExtension)" }
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.appendingPathComponent("\(stem).\(fileExtension)").path) {
            return "\(stem).\(fileExtension)"
        }
        var idx = 2
        while fm.fileExists(atPath: directory.appendingPathComponent("\(stem)-\(idx).\(fileExtension)").path) {
            idx += 1
        }
        return "\(stem)-\(idx).\(fileExtension)"
    }

    private func persistExpandedFolders() {
        guard workspaceFolderURL != nil else { return }
        userDefaults.set(Array(expandedFolderPaths), forKey: Self.lastExpandedFoldersDefaultsKey)
    }

    public func relativeWorkspacePath(for url: URL) -> String {
        guard let root = workspaceFolderURL else {
            return url.lastPathComponent
        }
        let rootPath = WorkspaceScanner.canonicalPath(for: root)
        let targetPath = WorkspaceScanner.canonicalPath(for: url)
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if targetPath.hasPrefix(prefix) {
            return String(targetPath.dropFirst(prefix.count))
        }
        return url.lastPathComponent
    }

    private func expandAncestorsIfInsideWorkspace(for fileURL: URL) {
        guard let rootURL = workspaceFolderURL else { return }
        let rootCanonical = WorkspaceScanner.canonicalPath(for: rootURL)
        let rootPrefix = rootCanonical.hasSuffix("/") ? rootCanonical : rootCanonical + "/"

        var changed = false
        var dir = fileURL.deletingLastPathComponent()
        while true {
            let dirCanonical = WorkspaceScanner.canonicalPath(for: dir)
            if dirCanonical == rootCanonical || !dirCanonical.hasPrefix(rootPrefix) {
                break
            }
            if expandedFolderPaths.insert(dirCanonical).inserted {
                changed = true
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path {
                break
            }
            dir = parent
        }
        if changed {
            persistExpandedFolders()
        }
    }

    private func startWatchingFolder(_ url: URL) {
        // Recursive FSEvents watching is now consolidated inside WorkspaceFileWatcher.
        syncFileWatcherTargets()
    }

    private func stopWatchingFolder() {
        folderWatchRefreshTask?.cancel()
        folderWatchRefreshTask = nil
    }

    func scheduleFolderWatchRefresh() {
        folderWatchRefreshTask?.cancel()
        folderWatchRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self, !Task.isCancelled, self.workspaceFolderURL != nil else { return }
            self.refreshWorkspaceTree(silent: true, runLint: false)
        }
    }

    func confirmDiscardUntitledIfDirty() -> Bool {
        guard currentFileURL == nil && isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to \"\(defaultUntitledFilename)\"?"
        alert.informativeText = "Your unsaved edits in the untitled buffer will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return saveDocumentAs()
        case .alertSecondButtonReturn:
            isDirty = false
            return true
        default:
            return false
        }
    }

    public func confirmDiscardIfDirty() -> Bool {
        syncActiveBufferDirtyState()

        var unsavedNames: [String] = unsavedBuffers.values
            .map { $0.url.lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if currentFileURL == nil && isDirty {
            unsavedNames.append(defaultUntitledFilename)
        }

        guard !unsavedNames.isEmpty else { return true }

        let alert = NSAlert()
        if unsavedNames.count == 1, let singleName = unsavedNames.first {
            alert.messageText = "Save changes to \"\(singleName)\"?"
            alert.informativeText = "Your unsaved PlantUML edits will be lost if you don't save them."
            alert.addButton(withTitle: "Save")
        } else {
            alert.messageText = "Save unsaved changes in \(unsavedNames.count) files?"
            let previewList = unsavedNames.prefix(8).map { "• \($0)" }.joined(separator: "\n")
            let suffix = unsavedNames.count > 8 ? "\n…and \(unsavedNames.count - 8) more" : ""
            alert.informativeText = "The following files have unsaved changes:\n\n\(previewList)\(suffix)"
            alert.addButton(withTitle: "Save All")
        }
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if unsavedNames.count == 1 {
                if let onlyPath = unsavedBuffers.keys.first {
                    return saveBuffer(forCanonicalPath: onlyPath)
                }
                return saveDocument()
            }
            return saveAllDocuments()
        case .alertSecondButtonReturn:
            unsavedBuffers.removeAll()
            isDirty = false
            return true
        default:
            return false
        }
    }

    private func saveSessionVisibility(for mode: DiagramDocumentMode) {
        switch mode {
        case .plantUML:
            plantUMLSessionTextVisible = isTextVisible
            plantUMLSessionInspectorVisible = isInspectorVisible
        case .bpmn:
            bpmnSessionTextVisible = isTextVisible
            bpmnSessionInspectorVisible = isInspectorVisible
        case .mermaid:
            plantUMLSessionTextVisible = isTextVisible
            plantUMLSessionInspectorVisible = isInspectorVisible
        case .likeC4:
            plantUMLSessionTextVisible = isTextVisible
            plantUMLSessionInspectorVisible = isInspectorVisible
        case .whiteboard:
            whiteboardSessionTextVisible = isTextVisible
            whiteboardSessionInspectorVisible = isInspectorVisible
        case .sqlDDL:
            sqlDDLSessionTextVisible = isTextVisible
            sqlDDLSessionInspectorVisible = isInspectorVisible
        case .markdown:
            markdownSessionTextVisible = isTextVisible
            markdownSessionInspectorVisible = isInspectorVisible
        case .swagger:
            swaggerSessionTextVisible = isTextVisible
            swaggerSessionInspectorVisible = isInspectorVisible
        case .jsonData:
            jsonDataSessionTextVisible = isTextVisible
            jsonDataSessionInspectorVisible = isInspectorVisible
        }
    }

    private func applyPaneVisibility(from previousMode: DiagramDocumentMode, to nextMode: DiagramDocumentMode) {
        if hasActiveDocument {
            saveSessionVisibility(for: previousMode)
        }

        if hasActiveDocument && previousMode == nextMode { return }

        if previousMode.isDiagramFormat != nextMode.isDiagramFormat {
            if previousMode.isDiagramFormat {
                diagramZoomPercent = zoomPercent
                zoomPercent = webDocZoomPercent
            } else {
                webDocZoomPercent = zoomPercent
                zoomPercent = diagramZoomPercent
            }
        }

        switch nextMode {
        case .bpmn:
            isTextVisible = bpmnSessionTextVisible
            isInspectorVisible = bpmnSessionInspectorVisible
        case .mermaid:
            isTextVisible = true
            isInspectorVisible = false
        case .likeC4:
            isTextVisible = true
            isInspectorVisible = false
        case .whiteboard:
            isTextVisible = whiteboardSessionTextVisible
            isInspectorVisible = whiteboardSessionInspectorVisible
        case .sqlDDL:
            isTextVisible = sqlDDLSessionTextVisible
            isInspectorVisible = sqlDDLSessionInspectorVisible
        case .markdown:
            isTextVisible = markdownSessionTextVisible
            isInspectorVisible = markdownSessionInspectorVisible
        case .swagger:
            isTextVisible = swaggerSessionTextVisible
            isInspectorVisible = swaggerSessionInspectorVisible
        case .jsonData:
            isTextVisible = jsonDataSessionTextVisible
            isInspectorVisible = jsonDataSessionInspectorVisible
        case .plantUML:
            isTextVisible = plantUMLSessionTextVisible
            isInspectorVisible = plantUMLSessionInspectorVisible
        }

        if !isTextVisible && !isDiagramVisible && !isInspectorVisible {
            isDiagramVisible = true
        }
    }

    func loadFreshContent(_ code: String, url: URL?, savedBaseline: String?, dirty: Bool, asPreview: Bool = false, preferredMode: DiagramDocumentMode? = nil) {
        if isCompareModeActive {
            exitCompareMode()
        }
        isSyncingFromInspector = true
        isSyncingFromBPMNCanvas = true
        isSyncingFromWhiteboardCanvas = true
        isSyncingFromSQLDDLCanvas = true
        renderTask?.cancel()
        bpmnImportTask?.cancel()
        whiteboardImportTask?.cancel()
        sqlDDLImportTask?.cancel()
        webPreviewTask?.cancel()

        if url == nil {
            untitledSessionID = UUID()
        }

        let previousMode = documentMode
        let previousCanonicalPath = currentFileURL.map { WorkspaceScanner.canonicalPath(for: $0) }
        let newCanonicalPath = url.map { WorkspaceScanner.canonicalPath(for: $0) }
        let isSwitchingFile = (newCanonicalPath != nil && newCanonicalPath != previousCanonicalPath)
        let detectedMode = (url == nil ? preferredMode : nil) ?? BPMNSupport.detectMode(for: url, content: code)
        applyPaneVisibility(from: previousMode, to: detectedMode)
        hasActiveDocument = true
        documentMode = detectedMode
        isBPMNSimulationActive = false
        sourceCode = code
        refreshLineCount()
        currentFileURL = url
        syncFileWatcherTargets()
        if isSwitchingFile, let newCanonicalPath {
            if let saved = ReadingPositionStore.shared.position(forCanonicalPath: newCanonicalPath) {
                if detectedMode == .markdown && saved.scrollY > 120 {
                    markdownRestoreScrollTrigger = (saved.scrollY, saved.scrollRatio, UUID())
                    showResumedReadingBanner("Resumed where you left off")
                } else if detectedMode != .markdown, isTextVisible, let line = saved.codeLine, line > 1 {
                    jumpToLineTrigger = (line, UUID())
                }
            } else {
                resumedReadingBannerText = nil
                markdownRestoreScrollTrigger = nil
            }
        }
        if draftReviewBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draftReviewTargetAnchor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            switch detectedMode {
            case .plantUML, .mermaid, .bpmn, .whiteboard, .likeC4:
                draftReviewTargetKind = .diagramElement
            case .markdown, .swagger, .sqlDDL, .jsonData:
                draftReviewTargetKind = .file
            }
        }
        if let url {
            registerOpenEditor(url, asPreview: asPreview && !dirty)
        }
        currentSavedBaseline = savedBaseline
        isDirty = dirty
        syntaxError = nil
        rawErrorSVG = nil
        showRawErrorDiagram = false
        engineErrorMessage = nil
        swaggerEndpointCount = 0
        swaggerSpecTitle = nil
        markdownWordCount = 0

        switch detectedMode {
        case .plantUML:
            bpmnElementCount = 0
            whiteboardElementCount = 0
            sqlDDLTableCount = 0
            sqlDDLRelationCount = 0
            params = DiagramParamsSyncEngine.parse(from: code)
            isSyncingFromInspector = false
            isSyncingFromBPMNCanvas = false
            isSyncingFromWhiteboardCanvas = false
            isSyncingFromSQLDDLCanvas = false
            scheduleRender(debounceNs: 10_000_000)
        case .mermaid:
            bpmnElementCount = 0
            whiteboardElementCount = 0
            sqlDDLTableCount = 0
            sqlDDLRelationCount = 0
            params = DiagramParameters()
            scheduleMermaidPreviewRefresh(debounceNs: 10_000_000)
        case .likeC4:
            bpmnElementCount = 0
            whiteboardElementCount = 0
            sqlDDLTableCount = 0
            sqlDDLRelationCount = 0
            params = DiagramParameters()
            scheduleLikeC4PreviewRefresh(debounceNs: 10_000_000)
        case .bpmn:
            whiteboardElementCount = 0
            sqlDDLTableCount = 0
            sqlDDLRelationCount = 0
            params = DiagramParameters()
            isSyncingFromInspector = false
            isSyncingFromBPMNCanvas = false
            isSyncingFromWhiteboardCanvas = false
            isSyncingFromSQLDDLCanvas = false
            if let err = BPMNXMLValidator.validate(code) {
                isRendering = false
                syntaxError = err
            } else {
                isRendering = true
                bpmnCanvasXML = code
                bpmnImportRevision &+= 1
            }
        case .whiteboard:
            bpmnElementCount = 0
            sqlDDLTableCount = 0
            sqlDDLRelationCount = 0
            params = DiagramParameters()
            isSyncingFromInspector = false
            isSyncingFromBPMNCanvas = false
            isSyncingFromWhiteboardCanvas = false
            isSyncingFromSQLDDLCanvas = false
            if let err = WhiteboardXMLValidator.validate(code) {
                isRendering = false
                syntaxError = err
            } else {
                isRendering = true
                whiteboardCanvasXML = code
                whiteboardImportRevision &+= 1
            }
        case .sqlDDL:
            bpmnElementCount = 0
            whiteboardElementCount = 0
            params = DiagramParameters()
            sqlDDLSyntax = SQLDDLSupport.detectSyntax(for: url, content: code)
            sqlDDLDialect = SQLDDLSupport.detectDialect(from: code)
            sqlWorkbenchMode = SQLDDLSupport.detectRecommendedWorkbenchMode(for: url, content: code, syntax: sqlDDLSyntax)
            isSyncingFromInspector = false
            isSyncingFromBPMNCanvas = false
            isSyncingFromWhiteboardCanvas = false
            isSyncingFromSQLDDLCanvas = false
            if sqlWorkbenchMode == .console {
                isTextVisible = true
                isDiagramVisible = true
                isInspectorVisible = false
            }
            if pgDockerStatus.databases.isEmpty {
                refreshPGDockerStatus()
            } else if activePGCatalog == nil && pgDockerStatus.containerRunning {
                refreshPGCatalog(for: pgSelectedDatabase, force: false)
            }
            if let err = SQLDDLValidator.validate(code) {
                isRendering = false
                syntaxError = err
            } else {
                isRendering = true
                sqlDDLCanvasSource = code
                sqlDDLImportRevision &+= 1
            }
        case .markdown:
            bpmnElementCount = 0
            whiteboardElementCount = 0
            sqlDDLTableCount = 0
            sqlDDLRelationCount = 0
            diagramPixelSize = .zero
            params = DiagramParameters()
            isSyncingFromInspector = false
            isSyncingFromBPMNCanvas = false
            isSyncingFromWhiteboardCanvas = false
            isSyncingFromSQLDDLCanvas = false
            isRendering = false
            refreshMarkdownEmbeddedDiagrams(for: sourceCode, fileURL: effectiveRenderDocumentURL)
            webPreviewRevision &+= 1
        case .swagger:
            bpmnElementCount = 0
            whiteboardElementCount = 0
            sqlDDLTableCount = 0
            sqlDDLRelationCount = 0
            diagramPixelSize = .zero
            params = DiagramParameters()
            isSyncingFromInspector = false
            isSyncingFromBPMNCanvas = false
            isSyncingFromWhiteboardCanvas = false
            isSyncingFromSQLDDLCanvas = false
            if code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                isRendering = false
                syntaxError = DiagramSyntaxError(line: 1, message: "Swagger/OpenAPI document is empty.")
            } else {
                isRendering = true
                webPreviewRevision &+= 1
            }
        case .jsonData:
            bpmnElementCount = 0
            whiteboardElementCount = 0
            sqlDDLTableCount = 0
            sqlDDLRelationCount = 0
            jsonDataNodeCount = 0
            diagramPixelSize = .zero
            params = DiagramParameters()
            jsonDataFlavor = JSONDataSupport.detectFlavor(for: url, content: code)
            isSyncingFromInspector = false
            isSyncingFromBPMNCanvas = false
            isSyncingFromWhiteboardCanvas = false
            isSyncingFromSQLDDLCanvas = false
            if let err = JSONDataValidator.validate(code, url: url, flavor: jsonDataFlavor) {
                isRendering = false
                syntaxError = err
            } else {
                isRendering = false
                webPreviewRevision &+= 1
            }
        }
        refreshActiveFileGitHistory()
    }

    // MARK: - Exports

    public func openExportJPEGSheet() {
        guard documentMode.isDiagramFormat else {
            showTransientStatus("Image export is available for PlantUML, BPMN, Whiteboard, and SQL ER diagrams")
            return
        }
        if documentMode == .plantUML, let bg = params.canvasBackgroundColor {
            exportOptions.backgroundColorHex = bg
        } else if documentMode == .bpmn || documentMode == .whiteboard || documentMode == .sqlDDL {
            exportOptions.backgroundColorHex = "#FFFFFF"
        }
        isExportSheetPresented = true
    }

    public func exportCurrentDiagramJPEG(options: JPEGExportOptions) async throws -> JPEGExportResult {
        if documentMode == .mermaid {
            guard let bridge = mermaidExportBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this Mermaid diagram.")
            }
            let scale: Double = {
                if case .scaleMultiplier(let s) = options.sizingMode { return s }
                return 2.0
            }()
            let pngData = try await bridge.exportPNGData(scale: scale)
            let metrics = PlantUMLRenderService.computeExportMetrics(
                baseWidth: max(1, Int(diagramPixelSize.width)),
                baseHeight: max(1, Int(diagramPixelSize.height)),
                sizingMode: options.sizingMode
            )
            return try PlantUMLRenderService.compositePNGToJPEG(
                pngData: pngData,
                quality: options.quality,
                backgroundColorHex: options.backgroundColorHex,
                dpi: metrics.effectiveDPI
            )
        }
        if documentMode == .likeC4 {
            guard let bridge = likeC4ExportBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this LikeC4 diagram.")
            }
            let scale: Double = {
                if case .scaleMultiplier(let s) = options.sizingMode { return s }
                return 2.0
            }()
            let pngData = try await bridge.exportPNGData(scale: scale)
            let metrics = PlantUMLRenderService.computeExportMetrics(
                baseWidth: max(1, Int(diagramPixelSize.width)),
                baseHeight: max(1, Int(diagramPixelSize.height)),
                sizingMode: options.sizingMode
            )
            return try PlantUMLRenderService.compositePNGToJPEG(
                pngData: pngData,
                quality: options.quality,
                backgroundColorHex: options.backgroundColorHex,
                dpi: metrics.effectiveDPI
            )
        }
        if documentMode == .sqlDDL {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix SQL/DBML syntax error at line \(err.line): \(err.message)")
            }
            guard let bridge = sqlDDLBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this SQL ER diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            let metrics = PlantUMLRenderService.computeExportMetrics(
                baseWidth: svgInfo.width,
                baseHeight: svgInfo.height,
                sizingMode: options.sizingMode
            )
            let pngData = try await bridge.rasterizePNG(
                targetWidth: metrics.pixelWidth,
                targetHeight: metrics.pixelHeight,
                backgroundHex: options.backgroundColorHex
            )
            return try PlantUMLRenderService.compositePNGToJPEG(
                pngData: pngData,
                quality: options.quality,
                backgroundColorHex: options.backgroundColorHex,
                dpi: metrics.effectiveDPI
            )
        }

        if documentMode == .whiteboard {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix Whiteboard XML error at line \(err.line): \(err.message)")
            }
            guard let bridge = whiteboardBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this whiteboard diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            let metrics = PlantUMLRenderService.computeExportMetrics(
                baseWidth: svgInfo.width,
                baseHeight: svgInfo.height,
                sizingMode: options.sizingMode
            )
            let pngData = try await bridge.rasterizePNG(
                targetWidth: metrics.pixelWidth,
                targetHeight: metrics.pixelHeight,
                backgroundHex: options.backgroundColorHex
            )
            return try PlantUMLRenderService.compositePNGToJPEG(
                pngData: pngData,
                quality: options.quality,
                backgroundColorHex: options.backgroundColorHex,
                dpi: metrics.effectiveDPI
            )
        }

        if documentMode == .bpmn {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix BPMN XML error at line \(err.line): \(err.message)")
            }
            guard let bridge = bpmnBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this BPMN 2.0 diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            let metrics = PlantUMLRenderService.computeExportMetrics(
                baseWidth: svgInfo.width,
                baseHeight: svgInfo.height,
                sizingMode: options.sizingMode
            )
            let pngData = try await bridge.rasterizePNG(
                targetWidth: metrics.pixelWidth,
                targetHeight: metrics.pixelHeight,
                backgroundHex: options.backgroundColorHex
            )
            return try PlantUMLRenderService.compositePNGToJPEG(
                pngData: pngData,
                quality: options.quality,
                backgroundColorHex: options.backgroundColorHex,
                dpi: metrics.effectiveDPI
            )
        }

        let baseW = max(1, Int(diagramPixelSize.width))
        return try await renderService.exportHighResJPEG(
            source: sourceCode,
            baseWidth: baseW,
            options: options,
            documentURL: effectiveRenderDocumentURL
        )
    }

    public func exportCurrentDiagramPNG(scaleMultiplier: Double = 2.0) async throws -> Data {
        if documentMode == .mermaid {
            guard let bridge = mermaidExportBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this Mermaid diagram.")
            }
            return try await bridge.exportPNGData(scale: scaleMultiplier)
        }
        if documentMode == .likeC4 {
            guard let bridge = likeC4ExportBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this LikeC4 diagram.")
            }
            return try await bridge.exportPNGData(scale: scaleMultiplier)
        }
        if documentMode == .sqlDDL {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix SQL/DBML syntax error at line \(err.line): \(err.message)")
            }
            guard let bridge = sqlDDLBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this SQL ER diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            let metrics = PlantUMLRenderService.computeExportMetrics(
                baseWidth: svgInfo.width,
                baseHeight: svgInfo.height,
                sizingMode: .scaleMultiplier(scaleMultiplier)
            )
            return try await bridge.rasterizePNG(
                targetWidth: metrics.pixelWidth,
                targetHeight: metrics.pixelHeight,
                backgroundHex: nil
            )
        }

        if documentMode == .whiteboard {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix Whiteboard XML error at line \(err.line): \(err.message)")
            }
            guard let bridge = whiteboardBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this whiteboard diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            let metrics = PlantUMLRenderService.computeExportMetrics(
                baseWidth: svgInfo.width,
                baseHeight: svgInfo.height,
                sizingMode: .scaleMultiplier(scaleMultiplier)
            )
            return try await bridge.rasterizePNG(
                targetWidth: metrics.pixelWidth,
                targetHeight: metrics.pixelHeight,
                backgroundHex: nil
            )
        }

        if documentMode == .bpmn {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix BPMN XML error at line \(err.line): \(err.message)")
            }
            guard let bridge = bpmnBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this BPMN 2.0 diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            let metrics = PlantUMLRenderService.computeExportMetrics(
                baseWidth: svgInfo.width,
                baseHeight: svgInfo.height,
                sizingMode: .scaleMultiplier(scaleMultiplier)
            )
            return try await bridge.rasterizePNG(
                targetWidth: metrics.pixelWidth,
                targetHeight: metrics.pixelHeight,
                backgroundHex: nil
            )
        }

        let baseW = max(1, Int(diagramPixelSize.width))
        return try await renderService.exportPNG(
            source: sourceCode,
            baseWidth: baseW,
            scaleMultiplier: scaleMultiplier,
            documentURL: effectiveRenderDocumentURL
        )
    }

    public func exportCurrentDiagramSVG() async throws -> Data {
        if documentMode == .mermaid {
            guard let bridge = mermaidExportBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this Mermaid diagram.")
            }
            let svg = try await bridge.exportSVG()
            return Data(svg.utf8)
        }
        if documentMode == .likeC4 {
            guard let bridge = likeC4ExportBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this LikeC4 diagram.")
            }
            let svg = try await bridge.exportSVG()
            return Data(svg.utf8)
        }
        if documentMode == .sqlDDL {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix SQL/DBML syntax error at line \(err.line): \(err.message)")
            }
            guard let bridge = sqlDDLBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this SQL ER diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            return Data(svgInfo.svg.utf8)
        }

        if documentMode == .whiteboard {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix Whiteboard XML error at line \(err.line): \(err.message)")
            }
            guard let bridge = whiteboardBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this whiteboard diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            return Data(svgInfo.svg.utf8)
        }

        if documentMode == .bpmn {
            if let err = syntaxError {
                throw PlantUMLServiceError.exportFailed("Fix BPMN XML error at line \(err.line): \(err.message)")
            }
            guard let bridge = bpmnBridge else {
                throw PlantUMLServiceError.exportFailed("Show the Diagram pane (⌘2) to export this BPMN 2.0 diagram.")
            }
            let svgInfo = try await bridge.exportSVG()
            return Data(svgInfo.svg.utf8)
        }

        return try await renderService.exportSVG(
            source: sourceCode,
            documentURL: effectiveRenderDocumentURL
        )
    }

    public func performJPEGExport() {
        let panel = NSSavePanel()
        panel.title = "Export High-Resolution JPEG"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.jpeg]
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        panel.nameFieldStringValue = "\(documentBaseName)-highres.jpg"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let opts = exportOptions

        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let result = try await exportCurrentDiagramJPEG(options: opts)
                try result.jpegData.write(to: destURL, options: .atomic)
                isExportSheetPresented = false
                showTransientStatus("Exported JPEG (\(result.pixelWidth)×\(result.pixelHeight) px @ \(result.effectiveDPI) DPI)")
            } catch {
                presentErrorAlert(title: "JPEG Export Failed", message: error.localizedDescription)
            }
        }
    }

    public func copyJPEGToClipboard() {
        guard documentMode.isDiagramFormat else {
            showTransientStatus("Image export is available for PlantUML and BPMN diagrams")
            return
        }
        Task { @MainActor in
            await copyJPEGToClipboardAsync()
        }
    }

    @discardableResult
    public func copyJPEGToClipboardAsync(into pasteboard: NSPasteboard = .general) async -> Bool {
        var opts = exportOptions
        if documentMode == .plantUML, let bg = params.canvasBackgroundColor {
            opts.backgroundColorHex = bg
        }

        isExporting = true
        defer { isExporting = false }

        do {
            let result = try await exportCurrentDiagramJPEG(options: opts)
            let item = NSPasteboardItem()
            item.setData(result.jpegData, forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier))
            if let image = NSImage(data: result.jpegData), let tiff = image.tiffRepresentation {
                item.setData(tiff, forType: .tiff)
            }
            pasteboard.clearContents()
            let ok = pasteboard.writeObjects([item])
            if ok {
                showTransientStatus("Copied JPEG to clipboard (\(result.pixelWidth)×\(result.pixelHeight) px)")
                return true
            }
            presentErrorAlert(title: "Clipboard Copy Failed", message: "macOS pasteboard rejected the rendered JPEG image.")
            return false
        } catch {
            presentErrorAlert(title: "Copy JPEG Failed", message: error.localizedDescription)
            return false
        }
    }

    public func exportPNGPanel() {
        guard documentMode.isDiagramFormat else {
            showTransientStatus("Image export is available for PlantUML and BPMN diagrams")
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export PNG Image"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.png]
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        panel.nameFieldStringValue = "\(documentBaseName).png"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let data = try await exportCurrentDiagramPNG(scaleMultiplier: 2.0)
                try data.write(to: destURL, options: .atomic)
                showTransientStatus("Exported PNG to \(destURL.lastPathComponent)")
            } catch {
                presentErrorAlert(title: "PNG Export Failed", message: error.localizedDescription)
            }
        }
    }

    public func exportSVGPanel() {
        guard documentMode.isDiagramFormat else {
            showTransientStatus("Image export is available for PlantUML and BPMN diagrams")
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export Vector SVG"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.svg]
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        panel.nameFieldStringValue = "\(documentBaseName).svg"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let data = try await exportCurrentDiagramSVG()
                try data.write(to: destURL, options: .atomic)
                showTransientStatus("Exported SVG to \(destURL.lastPathComponent)")
            } catch {
                presentErrorAlert(title: "SVG Export Failed", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Pane Toggles

    public func toggleSidebarPane() {
        if isDiagramFullScreen {
            isDiagramFullScreen = false
            isSidebarVisible = true
            persistWindowLayoutPreferences()
            return
        }
        isSidebarVisible.toggle()
        persistWindowLayoutPreferences()
    }

    public func openWorkspaceSearch(prefillSelection: String? = nil) {
        guard workspaceFolderURL != nil else {
            showTransientStatus("Open a workspace folder to search files")
            return
        }
        if isDiagramFullScreen {
            isDiagramFullScreen = false
        }
        sidebarTab = .search
        isSidebarVisible = true
        workspaceSearchFocusNonce = UUID()
        persistWindowLayoutPreferences()
        if let prefill = prefillSelection?.trimmingCharacters(in: .whitespacesAndNewlines),
           !prefill.isEmpty {
            workspaceSearchQuery = prefill
            scheduleWorkspaceSearch(debounceNs: 0)
        }
    }

    public func scheduleWorkspaceSearch(debounceNs: UInt64 = 160_000_000) {
        workspaceSearchTask?.cancel()
        let query = workspaceSearchQuery
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            isSearchingWorkspace = false
            workspaceSearchResult = nil
            return
        }
        guard let root = workspaceScanResult?.rootNode else {
            isSearchingWorkspace = false
            workspaceSearchResult = nil
            return
        }

        let options = WorkspaceSearchOptions(
            query: query,
            isCaseSensitive: workspaceSearchCaseSensitive,
            isWholeWord: workspaceSearchWholeWord,
            isRegex: workspaceSearchUseRegex,
            fileTypeFilter: workspaceSearchFileTypeFilter
        )
        var mutableUnsavedMap: [String: String] = [:]
        for (path, buf) in unsavedBuffers {
            mutableUnsavedMap[path] = buf.content
        }
        if let activePath = activeCanonicalFilePath {
            mutableUnsavedMap[activePath] = sourceCode
        }
        let unsavedMap = mutableUnsavedMap

        isSearchingWorkspace = true
        workspaceSearchTask = Task { [weak self] in
            if debounceNs > 0 {
                do {
                    try await Task.sleep(nanoseconds: debounceNs)
                } catch {
                    return
                }
            }
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .userInitiated) {
                WorkspaceSearchEngine.search(
                    root: root,
                    options: options,
                    unsavedContentsByCanonicalPath: unsavedMap
                )
            }.value
            guard let self, !Task.isCancelled else { return }
            self.isSearchingWorkspace = false
            self.workspaceSearchResult = result
        }
    }

    public func openSearchMatch(fileResult: WorkspaceSearchFileResult, match: WorkspaceSearchMatch, pin: Bool = false) {
        openFile(at: fileResult.node.url, asPreview: !pin)
        if !isTextVisible {
            isTextVisible = true
            saveSessionVisibility(for: documentMode)
        }
        focusedTreeEntryID = fileResult.id
        jumpToLineTrigger = (match.lineNumber, UUID())
    }

    public func toggleActivityTab(_ tab: SidebarTab) {
        if isDiagramFullScreen {
            isDiagramFullScreen = false
            sidebarTab = tab
            isSidebarVisible = true
            if tab == .search { workspaceSearchFocusNonce = UUID() }
            persistWindowLayoutPreferences()
            return
        }
        if isSidebarVisible && sidebarTab == tab {
            isSidebarVisible = false
        } else {
            sidebarTab = tab
            isSidebarVisible = true
            if tab == .search { workspaceSearchFocusNonce = UUID() }
        }
        persistWindowLayoutPreferences()
    }

    public func toggleDiagramPlacement() {
        if isDiagramFullScreen {
            isDiagramFullScreen = false
        }
        if !isDiagramVisible {
            isDiagramVisible = true
        }
        diagramPlacement = (diagramPlacement == .beside) ? .below : .beside
        persistWindowLayoutPreferences()
    }

    // MARK: - Open Editors Management

    public var openEditorsList: [OpenEditorItem] {
        var items: [OpenEditorItem] = openEditorURLs.map { url in
            let standardized = url.standardizedFileURL
            let canonical = WorkspaceScanner.canonicalPath(for: standardized)
            let isActive = (activeCanonicalFilePath == canonical)
            let dirty = isActive ? isDirty : (unsavedBuffers[canonical] != nil)
            let mode: DiagramDocumentMode = isActive ? documentMode : BPMNSupport.detectMode(for: standardized, content: "")
            return OpenEditorItem(
                id: canonical,
                url: standardized,
                title: standardized.lastPathComponent,
                subtitlePath: openEditorSubtitlePath(for: standardized),
                documentMode: mode,
                isDirty: dirty,
                isActive: isActive,
                isPreview: (previewEditorCanonicalPath == canonical) && !dirty
            )
        }

        if hasActiveDocument && currentFileURL == nil {
            let untitledItem = OpenEditorItem(
                id: "untitled:\(untitledSessionID.uuidString)",
                url: nil,
                title: defaultUntitledFilename,
                subtitlePath: nil,
                documentMode: documentMode,
                isDirty: isDirty,
                isActive: true,
                isPreview: false
            )
            items.insert(untitledItem, at: 0)
        }

        return items
    }

    public func clearToWelcomePage() {
        if isCompareModeActive {
            exitCompareMode()
        }
        isSyncingFromInspector = true
        isSyncingFromBPMNCanvas = true
        isSyncingFromWhiteboardCanvas = true
        isSyncingFromSQLDDLCanvas = true
        renderTask?.cancel()
        bpmnImportTask?.cancel()
        whiteboardImportTask?.cancel()
        sqlDDLImportTask?.cancel()
        webPreviewTask?.cancel()

        hasActiveDocument = false
        currentFileURL = nil
        currentSavedBaseline = nil
        isDirty = false
        isDiagramFullScreen = false
        documentMode = .plantUML
        isBPMNSimulationActive = false
        sourceCode = ""
        refreshLineCount()
        lastValidSVG = ""
        syntaxError = nil
        rawErrorSVG = nil
        showRawErrorDiagram = false
        engineErrorMessage = nil
        bpmnElementCount = 0
        whiteboardElementCount = 0
        sqlDDLTableCount = 0
        sqlDDLRelationCount = 0
        swaggerEndpointCount = 0
        swaggerSpecTitle = nil
        markdownWordCount = 0
        jsonDataNodeCount = 0
        isPGResultsDrawerVisible = false
        params = DiagramParameters()
        isSyncingFromInspector = false
        isSyncingFromBPMNCanvas = false
        isSyncingFromWhiteboardCanvas = false
        isSyncingFromSQLDDLCanvas = false
    }

    private func openEditorSubtitlePath(for url: URL) -> String? {
        let parent = url.deletingLastPathComponent()
        if let root = workspaceFolderURL?.standardizedFileURL {
            let rootPath = WorkspaceScanner.canonicalPath(for: root)
            let parentPath = WorkspaceScanner.canonicalPath(for: parent)
            if parentPath == rootPath {
                return nil
            }
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            if parentPath.hasPrefix(prefix) {
                return String(parentPath.dropFirst(prefix.count))
            }
        }
        let folderName = parent.lastPathComponent
        return folderName.isEmpty ? nil : folderName
    }

    private func registerOpenEditor(_ url: URL, asPreview: Bool = false) {
        let standardized = url.standardizedFileURL
        let canonical = WorkspaceScanner.canonicalPath(for: standardized)

        if openEditorURLs.contains(where: { WorkspaceScanner.canonicalPath(for: $0) == canonical }) {
            if !asPreview && previewEditorCanonicalPath == canonical {
                previewEditorCanonicalPath = nil
            }
            return
        }

        if asPreview {
            if let oldPreview = previewEditorCanonicalPath,
               unsavedBuffers[oldPreview] == nil,
               let idx = openEditorURLs.firstIndex(where: { WorkspaceScanner.canonicalPath(for: $0) == oldPreview }) {
                openEditorURLs[idx] = standardized
                previewEditorCanonicalPath = canonical
                return
            }
            openEditorURLs.append(standardized)
            previewEditorCanonicalPath = canonical
        } else {
            openEditorURLs.append(standardized)
        }
    }

    public func pinOpenEditor(_ item: OpenEditorItem) {
        if previewEditorCanonicalPath == item.id {
            previewEditorCanonicalPath = nil
        }
    }

    public func selectOpenEditor(_ item: OpenEditorItem) {
        guard !item.isActive else { return }
        if let url = item.url {
            openFile(at: url, asPreview: item.isPreview)
        }
    }

    public func saveOpenEditor(_ item: OpenEditorItem) {
        if item.isActive {
            _ = saveDocument()
        } else if item.url != nil {
            _ = saveBuffer(forCanonicalPath: item.id)
        }
    }

    public func canCloseOpenEditorsToRight(of item: OpenEditorItem) -> Bool {
        let items = openEditorsList
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return false }
        return idx + 1 < items.count
    }

    public func closeOpenEditorsToRight(of item: OpenEditorItem) {
        let items = openEditorsList
        guard let idx = items.firstIndex(where: { $0.id == item.id }),
              idx + 1 < items.count else { return }
        let targets = Array(items[(idx + 1)...])
        guard confirmAndResolveDirtyEditors(targets) else { return }

        let targetIDs = Set(targets.map(\.id))
        if let preview = previewEditorCanonicalPath, targetIDs.contains(preview) {
            previewEditorCanonicalPath = nil
        }
        openEditorURLs.removeAll { targetIDs.contains(WorkspaceScanner.canonicalPath(for: $0)) }

        if targets.contains(where: \.isActive) {
            if let url = item.url {
                openFile(at: url, asPreview: item.isPreview)
            } else {
                createBlankDiagram()
            }
        }
    }

    public func closeAllOpenEditors() {
        let items = openEditorsList
        guard !items.isEmpty else { return }
        guard confirmAndResolveDirtyEditors(items) else { return }

        previewEditorCanonicalPath = nil
        openEditorURLs.removeAll()
        clearToWelcomePage()
    }

    private func confirmAndResolveDirtyEditors(_ items: [OpenEditorItem]) -> Bool {
        for target in items where target.isDirty {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Do you want to save the changes made to “\(target.title)”?"
            alert.informativeText = "Your changes will be lost if you close this editor without saving."
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")

            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                if target.isActive {
                    guard saveDocument() else { return false }
                } else if target.url != nil {
                    guard saveBuffer(forCanonicalPath: target.id) else { return false }
                }
            case .alertSecondButtonReturn:
                if target.isActive {
                    isDirty = false
                    if let url = target.url {
                        unsavedBuffers.removeValue(forKey: WorkspaceScanner.canonicalPath(for: url))
                    }
                } else {
                    unsavedBuffers.removeValue(forKey: target.id)
                }
            default:
                return false
            }
        }
        return true
    }

    public func closeActiveTab() {
        guard hasActiveDocument else { return }
        if let active = openEditorsList.first(where: \.isActive) {
            closeOpenEditor(active)
        } else {
            guard confirmDiscardUntitledIfDirty() else { return }
            clearToWelcomePage()
        }
    }

    func finishClosingDeletedFile(canonicalPath: String) {
        isDirty = false
        hasExternalDiskConflict = false
        unsavedBuffers.removeValue(forKey: canonicalPath)
        if let item = openEditorsList.first(where: { $0.id == canonicalPath }) {
            closeOpenEditor(item)
        } else {
            openEditorURLs.removeAll { WorkspaceScanner.canonicalPath(for: $0) == canonicalPath }
        }
        if activeCanonicalFilePath == canonicalPath {
            currentFileURL = nil
            hasActiveDocument = false
        }
    }

    public func closeOpenEditor(_ item: OpenEditorItem) {
        guard confirmAndResolveDirtyEditors([item]) else { return }
        if previewEditorCanonicalPath == item.id {
            previewEditorCanonicalPath = nil
        }

        if let url = item.url {
            let targetCanonical = WorkspaceScanner.canonicalPath(for: url)
            let removedIndex = openEditorURLs.firstIndex(where: { WorkspaceScanner.canonicalPath(for: $0) == targetCanonical })
            openEditorURLs.removeAll(where: { WorkspaceScanner.canonicalPath(for: $0) == targetCanonical })

            if item.isActive {
                if !openEditorURLs.isEmpty {
                    let nextIdx = min(removedIndex ?? 0, openEditorURLs.count - 1)
                    openFile(at: openEditorURLs[nextIdx])
                } else {
                    clearToWelcomePage()
                }
            }
        } else if item.isActive {
            if !openEditorURLs.isEmpty {
                openFile(at: openEditorURLs[0])
            } else {
                clearToWelcomePage()
            }
        }
    }

    public func toggleTextPane() {
        if isDiagramFullScreen {
            isDiagramFullScreen = false
            isTextVisible = true
            saveSessionVisibility(for: documentMode)
            persistWindowLayoutPreferences()
            return
        }
        if isTextVisible && !isDiagramVisible && !isInspectorVisible {
            showTransientStatus("At least one content pane must remain visible")
            return
        }
        isTextVisible.toggle()
        if !isTextVisible {
            markdownFormatTrigger = nil
            editorUtilityTrigger = nil
            insertTextTrigger = nil
        }
        saveSessionVisibility(for: documentMode)
        persistWindowLayoutPreferences()
    }

    public func toggleDiagramPane() {
        if isDiagramFullScreen {
            isDiagramFullScreen = false
            persistWindowLayoutPreferences()
            return
        }
        if isDiagramVisible && !isTextVisible && !isInspectorVisible {
            showTransientStatus("At least one content pane must remain visible")
            return
        }
        isDiagramVisible.toggle()
        persistWindowLayoutPreferences()
    }

    public func toggleParamsPane() {
        if isDiagramFullScreen {
            isDiagramFullScreen = false
            isInspectorVisible = true
            saveSessionVisibility(for: documentMode)
            persistWindowLayoutPreferences()
            return
        }
        if isInspectorVisible && !isTextVisible && !isDiagramVisible {
            showTransientStatus("At least one content pane must remain visible")
            return
        }
        isInspectorVisible.toggle()
        saveSessionVisibility(for: documentMode)
        persistWindowLayoutPreferences()
    }

    public func toggleDiagramFullScreen() {
        if !isDiagramFullScreen {
            if !isDiagramVisible {
                isDiagramVisible = true
            }
            isDiagramFullScreen = true
        } else {
            isDiagramFullScreen = false
        }
    }

    public func exitDiagramFullScreen() {
        isDiagramFullScreen = false
    }

    public func toggleBPMNSimulation() {
        guard documentMode == .bpmn else { return }
        if !isDiagramVisible {
            isDiagramVisible = true
        }
        isBPMNSimulationActive.toggle()
        bpmnSimulationToggleNonce = UUID()
        showTransientStatus(isBPMNSimulationActive ? "Token simulation started — click Start Event to run marbles" : "Token simulation stopped")
    }

    public func resetBPMNSimulation() {
        guard documentMode == .bpmn else { return }
        bpmnSimulationResetNonce = UUID()
        showTransientStatus("Token simulation reset")
    }

    public func setAppearanceTheme(_ theme: StudioAppearanceTheme) {
        guard appearanceTheme != theme else { return }
        appearanceTheme = theme
        userDefaults.set(theme.rawValue, forKey: Self.appearanceThemeDefaultsKey)
        showTransientStatus("Theme: \(theme.rawValue)")
    }

    public func toggleAppearanceTheme() {
        setAppearanceTheme(appearanceTheme.next)
    }

    public func updateCursorPosition(line: Int, column: Int) {
        let clampedLine = max(1, line)
        let clampedCol = max(1, column)
        if cursorLine != clampedLine {
            cursorLine = clampedLine
        }
        if cursorColumn != clampedCol {
            cursorColumn = clampedCol
        }
    }

    public func handleBPMNSimulationStateChanged(_ active: Bool) {
        guard documentMode == .bpmn else { return }
        isBPMNSimulationActive = active
    }

    // MARK: - Zoom & Navigation

    public func zoomIn() {
        zoomPercent = min(400, zoomPercent + 20)
    }

    public func zoomOut() {
        zoomPercent = max(25, zoomPercent - 20)
    }

    public func resetZoom() {
        zoomPercent = 100
    }

    public func zoomToFit() {
        zoomFitNonce = UUID()
    }

    public func jumpToSyntaxErrorLine() {
        guard let line = syntaxError?.line else { return }
        if isDiagramFullScreen {
            isDiagramFullScreen = false
        }
        if !isTextVisible {
            isTextVisible = true
            saveSessionVisibility(for: documentMode)
        }
        jumpToLineTrigger = (line, UUID())
    }

    // MARK: - BPMN CallActivity Cross-File Navigation

    public var canNavigateBack: Bool {
        !navigationBackStack.isEmpty
    }

    public var canNavigateForward: Bool {
        !navigationForwardStack.isEmpty
    }

    public var navigationBackEntry: NavigationHistoryEntry? {
        navigationBackStack.last
    }

    public var navigationForwardEntry: NavigationHistoryEntry? {
        navigationForwardStack.last
    }

    public var navigationBackTooltip: String {
        guard let back = navigationBackStack.last else { return "Navigate Back" }
        let chain = (navigationBackStack.map(\.displayName) + [documentBaseName]).joined(separator: " → ")
        return "Back to \(back.fileName) (⌘[)\nHistory: \(chain)"
    }

    public func resolveCalledBPMNProcess(_ calledElement: String) -> BPMNProcessIndexEntry? {
        let trimmed = calledElement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let activeCanonical = activeCanonicalFilePath
        let preferredDir = currentFileURL?.deletingLastPathComponent()

        // 1. Check unsaved BPMN buffers first (live edits)
        var bufferMatches: [BPMNProcessIndexEntry] = []
        for (path, buffer) in unsavedBuffers {
            if path == activeCanonical { continue }
            guard BPMNSupport.detectMode(for: buffer.url, content: buffer.content) == .bpmn else { continue }
            for def in BPMNProcessIndexer.extractProcesses(from: buffer.content) where def.id == trimmed {
                bufferMatches.append(
                    BPMNProcessIndexEntry(
                        processID: def.id,
                        processName: def.name,
                        fileURL: buffer.url.standardizedFileURL,
                        canonicalPath: path
                    )
                )
            }
        }
        if !bufferMatches.isEmpty {
            return BPMNProcessIndexer.resolve(
                processID: trimmed,
                in: [trimmed: bufferMatches],
                preferredDirectory: preferredDir
            )
        }

        // 2. Check workspace scan index (skipping dirty files whose in-memory XML removed this process ID)
        if let index = workspaceScanResult?.bpmnProcessIndex, let rawBucket = index[trimmed], !rawBucket.isEmpty {
            let liveBucket = rawBucket.filter { entry in
                guard entry.canonicalPath != activeCanonical else { return false }
                if let dirtyBuf = unsavedBuffers[entry.canonicalPath] {
                    return BPMNProcessIndexer.extractProcesses(from: dirtyBuf.content).contains(where: { $0.id == trimmed })
                }
                return true
            }
            if let hit = BPMNProcessIndexer.resolve(
                processID: trimmed,
                in: [trimmed: liveBucket],
                preferredDirectory: preferredDir
            ) {
                return hit
            }
        }

        // 3. Fallback when single file opened without a workspace folder: check sibling BPMN files
        if workspaceScanResult == nil, let siblingDir = preferredDir {
            let siblingIndex = BPMNProcessIndexer.indexDirectory(at: siblingDir)
            if let hit = BPMNProcessIndexer.resolve(processID: trimmed, in: siblingIndex, preferredDirectory: siblingDir),
               hit.canonicalPath != activeCanonical {
                return hit
            }
        }

        return nil
    }

    public func openCalledBPMNProcess(calledElement: String, sourceElementID: String? = nil, elementName: String? = nil) {
        guard !isBPMNSimulationActive else { return }
        let trimmed = calledElement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        callActivityNavigationError = nil

        if BPMNProcessIndexer.extractProcesses(from: sourceCode).contains(where: { $0.id == trimmed }) {
            if let sourceElementID, let line = resolveBPMNElementLine(sourceElementID) {
                jumpToLineTrigger = (line, UUID())
            }
            showTransientStatus("Process “\(trimmed)” is defined in this file")
            return
        }

        guard let target = resolveCalledBPMNProcess(trimmed) else {
            let needsWorkspace = workspaceFolderURL == nil
            let msg = needsWorkspace
                ? "Process “\(trimmed)” not found in this folder — open a workspace folder to resolve cross-file Call Activities."
                : "Called process “\(trimmed)” was not found in any .bpmn file in this workspace."
            callActivityNavigationError = CallActivityNavigationError(
                calledElement: trimmed,
                sourceElementID: sourceElementID,
                message: msg,
                needsWorkspaceFolder: needsWorkspace
            )
            showTransientStatus("Missing target process “\(trimmed)”", isWarning: true)
            return
        }

        guard FileManager.default.fileExists(atPath: target.fileURL.path) else {
            callActivityNavigationError = CallActivityNavigationError(
                calledElement: trimmed,
                sourceElementID: sourceElementID,
                message: "Target file “\(target.fileURL.lastPathComponent)” for process “\(trimmed)” no longer exists on disk.",
                needsWorkspaceFolder: false
            )
            refreshWorkspaceTree(silent: true)
            showTransientStatus("Target file missing for “\(trimmed)”", isWarning: true)
            return
        }

        guard confirmDiscardUntitledIfDirty() else { return }

        if let currentURL = currentFileURL {
            navigationBackStack.append(makeHistoryEntry(for: currentURL, sourceElementID: sourceElementID, calledElement: trimmed))
            if navigationBackStack.count > 40 {
                navigationBackStack.removeFirst(navigationBackStack.count - 40)
            }
        }
        navigationForwardStack.removeAll()

        openFile(at: target.fileURL, historyBehavior: .preserve)
        focusedTreeEntryID = target.canonicalPath
        sidebarScrollToEntryRequest = (target.canonicalPath, UUID())
        showTransientStatus("Opened “\(trimmed)” → \(target.fileURL.lastPathComponent)")
    }

    public func navigateBack() {
        guard let target = navigationBackStack.last else { return }
        guard confirmDiscardUntitledIfDirty() else { return }
        guard FileManager.default.fileExists(atPath: target.fileURL.path) else {
            navigationBackStack.removeLast()
            showTransientStatus("Previous file “\(target.fileName)” no longer exists", isWarning: true)
            return
        }

        if let currentURL = currentFileURL {
            navigationForwardStack.append(makeHistoryEntry(for: currentURL))
        }
        navigationBackStack.removeLast()

        openFile(at: target.fileURL, historyBehavior: .preserve)
        focusedTreeEntryID = target.canonicalPath
        sidebarScrollToEntryRequest = (target.canonicalPath, UUID())
        showTransientStatus("Returned to \(target.fileName)")
    }

    public func navigateForward() {
        guard let target = navigationForwardStack.last else { return }
        guard confirmDiscardUntitledIfDirty() else { return }
        guard FileManager.default.fileExists(atPath: target.fileURL.path) else {
            navigationForwardStack.removeLast()
            showTransientStatus("Forward file “\(target.fileName)” no longer exists", isWarning: true)
            return
        }

        if let currentURL = currentFileURL {
            navigationBackStack.append(makeHistoryEntry(for: currentURL))
        }
        navigationForwardStack.removeLast()

        openFile(at: target.fileURL, historyBehavior: .preserve)
        focusedTreeEntryID = target.canonicalPath
        sidebarScrollToEntryRequest = (target.canonicalPath, UUID())
        showTransientStatus("Opened \(target.fileName)")
    }

    public func dismissCallActivityNavigationError() {
        callActivityNavigationError = nil
    }

    func clearNavigationHistory() {
        navigationBackStack.removeAll()
        navigationForwardStack.removeAll()
        callActivityNavigationError = nil
    }

    private func makeHistoryEntry(
        for url: URL,
        sourceElementID: String? = nil,
        calledElement: String? = nil
    ) -> NavigationHistoryEntry {
        let standardized = url.standardizedFileURL
        return NavigationHistoryEntry(
            fileURL: standardized,
            canonicalPath: WorkspaceScanner.canonicalPath(for: standardized),
            displayName: standardized.deletingPathExtension().lastPathComponent,
            fileName: standardized.lastPathComponent,
            sourceElementID: sourceElementID,
            calledElement: calledElement
        )
    }

    private static func migratedNavigationEntry(
        _ entry: NavigationHistoryEntry,
        oldCanonical: String,
        oldPrefix: String,
        destURL: URL,
        newCanonical: String
    ) -> NavigationHistoryEntry {
        let updatedURL: URL?
        if entry.canonicalPath == oldCanonical {
            updatedURL = destURL
        } else if entry.canonicalPath.hasPrefix(oldPrefix) {
            let suffix = String(entry.canonicalPath.dropFirst(oldPrefix.count))
            updatedURL = destURL.appendingPathComponent(suffix).standardizedFileURL
        } else {
            updatedURL = nil
        }
        guard let updatedURL else { return entry }
        return NavigationHistoryEntry(
            id: entry.id,
            fileURL: updatedURL,
            canonicalPath: WorkspaceScanner.canonicalPath(for: updatedURL),
            displayName: updatedURL.deletingPathExtension().lastPathComponent,
            fileName: updatedURL.lastPathComponent,
            sourceElementID: entry.sourceElementID,
            calledElement: entry.calledElement
        )
    }

    public func resolveDiagramHit(_ hit: DiagramHitContext) -> DiagramSourceLocation? {
        DiagramSourceNavigator.resolve(
            hit: hit,
            in: sourceCode,
            sourceLineOffset: lastValidSourceLineOffset
        )
    }

    public func navigateToDiagramSource(_ location: DiagramSourceLocation) {
        if isDiagramFullScreen {
            isDiagramFullScreen = false
        }
        if !isTextVisible {
            isTextVisible = true
            plantUMLSessionTextVisible = true
        }
        jumpToLineTrigger = (location.line, UUID())
        showTransientStatus("Line \(location.line): \(location.displayLabel)")
    }

    public func resolveBPMNElementLine(_ elementID: String) -> Int? {
        BPMNSourceNavigator.resolveLine(elementID: elementID, in: sourceCode)
    }

    public func navigateToSourceLine(_ line: Int, label: String) {
        if isDiagramFullScreen {
            isDiagramFullScreen = false
        }
        if !isTextVisible {
            isTextVisible = true
            saveSessionVisibility(for: documentMode)
        }
        jumpToLineTrigger = (line, UUID())
        showTransientStatus("Line \(line): \(label)")
    }

    public func reloadDiagramPreview() {
        previewReloadNonce = UUID()
        switch documentMode {
        case .bpmn:
            if let err = BPMNXMLValidator.validate(sourceCode) {
                syntaxError = err
            } else {
                syntaxError = nil
                isRendering = true
                bpmnCanvasXML = sourceCode
                bpmnImportRevision &+= 1
            }
        case .mermaid:
            scheduleMermaidPreviewRefresh(debounceNs: 0)
        case .likeC4:
            scheduleLikeC4PreviewRefresh(debounceNs: 0)
        case .whiteboard:
            if let err = WhiteboardXMLValidator.validate(sourceCode) {
                syntaxError = err
            } else {
                syntaxError = nil
                isRendering = true
                whiteboardCanvasXML = sourceCode
                whiteboardImportRevision &+= 1
            }
        case .sqlDDL:
            if let err = SQLDDLValidator.validate(sourceCode) {
                syntaxError = err
            } else {
                syntaxError = nil
                isRendering = true
                sqlDDLCanvasSource = sourceCode
                sqlDDLImportRevision &+= 1
            }
        case .plantUML:
            scheduleRender(debounceNs: 0)
        case .markdown:
            syntaxError = nil
            markdownPlantUMLCache.removeAll()
            refreshMarkdownEmbeddedDiagrams(for: sourceCode, fileURL: effectiveRenderDocumentURL)
            webPreviewRevision &+= 1
        case .swagger:
            if sourceCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                syntaxError = DiagramSyntaxError(line: 1, message: "Swagger/OpenAPI document is empty.")
            } else {
                syntaxError = nil
                isRendering = true
                webPreviewRevision &+= 1
            }
        case .jsonData:
            jsonDataFlavor = JSONDataSupport.detectFlavor(for: currentFileURL, content: sourceCode)
            if let err = JSONDataValidator.validate(sourceCode, url: currentFileURL, flavor: jsonDataFlavor) {
                syntaxError = err
            } else {
                syntaxError = nil
                webPreviewRevision &+= 1
            }
        }
        showTransientStatus("Preview reloaded")
    }

    public func clearRecentWorkspaces() {
        RecentWorkspacesStore.clear(userDefaults: userDefaults)
        recentWorkspaces = []
    }

    public func shutdown(terminateRenderService: Bool = true) {
        persistWindowLayoutPreferences()
        branchChatEngine.cancelAllRuns()
        streamingChatIDs.removeAll()
        inFlightAssistantBuffers.removeAll()
        if let repoRoot = gitSnapshot.repoRootURL, !activeWorktreeHandlesByChatID.isEmpty {
            let handles = Array(activeWorktreeHandlesByChatID.values)
            activeWorktreeHandlesByChatID.removeAll()
            for handle in handles {
                GitService.removeTemporaryWorktree(handle, repoRootURL: repoRoot)
            }
        }
        impactGraphTask?.cancel()
        branchChatLoadTask?.cancel()
        agentSessionsTask?.cancel()
        linkedSessionsTask?.cancel()
        walkthroughTask?.cancel()
        fileProvenanceTask?.cancel()
        secondarySplitRenderTask?.cancel()
        compareTask?.cancel()
        gitRefreshTask?.cancel()
        gitFileHistoryTask?.cancel()
        renderTask?.cancel()
        bpmnImportTask?.cancel()
        whiteboardImportTask?.cancel()
        sqlDDLImportTask?.cancel()
        webPreviewTask?.cancel()
        markdownDiagramTask?.cancel()
        workspaceScanTask?.cancel()
        workspaceSearchTask?.cancel()
        stopWatchingFolder()
        stopAgentFileWatcher()
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appActiveObserver = nil
        }
        if let observer = recentWorkspacesObserver {
            NotificationCenter.default.removeObserver(observer)
            recentWorkspacesObserver = nil
        }
        if terminateRenderService {
            renderService.terminateSynchronously()
        }
    }

    public func shutdownAsync(terminateRenderService: Bool = true) async {
        persistWindowLayoutPreferences()
        branchChatEngine.cancelAllRuns()
        streamingChatIDs.removeAll()
        inFlightAssistantBuffers.removeAll()
        if let repoRoot = gitSnapshot.repoRootURL, !activeWorktreeHandlesByChatID.isEmpty {
            let handles = Array(activeWorktreeHandlesByChatID.values)
            activeWorktreeHandlesByChatID.removeAll()
            for handle in handles {
                GitService.removeTemporaryWorktree(handle, repoRootURL: repoRoot)
            }
        }
        impactGraphTask?.cancel()
        branchChatLoadTask?.cancel()
        agentSessionsTask?.cancel()
        linkedSessionsTask?.cancel()
        walkthroughTask?.cancel()
        fileProvenanceTask?.cancel()
        secondarySplitRenderTask?.cancel()
        compareTask?.cancel()
        gitRefreshTask?.cancel()
        gitFileHistoryTask?.cancel()
        renderTask?.cancel()
        bpmnImportTask?.cancel()
        whiteboardImportTask?.cancel()
        sqlDDLImportTask?.cancel()
        webPreviewTask?.cancel()
        markdownDiagramTask?.cancel()
        workspaceScanTask?.cancel()
        workspaceSearchTask?.cancel()
        stopWatchingFolder()
        stopAgentFileWatcher()
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appActiveObserver = nil
        }
        if let observer = recentWorkspacesObserver {
            NotificationCenter.default.removeObserver(observer)
            recentWorkspacesObserver = nil
        }
        if terminateRenderService {
            await renderService.shutdown()
        }
    }

    public func persistWindowLayoutPreferences() {
        guard shouldPersistPreferences else { return }
        if hasActiveDocument {
            saveSessionVisibility(for: documentMode)
        }
        let prefs = WindowLayoutPreferences(
            diagramPlacement: diagramPlacement.rawValue,
            isSidebarVisible: isSidebarVisible,
            sidebarTab: sidebarTab.rawValue,
            isDiagramVisible: isDiagramVisible,
            plantUMLTextVisible: plantUMLSessionTextVisible,
            plantUMLInspectorVisible: plantUMLSessionInspectorVisible,
            bpmnTextVisible: bpmnSessionTextVisible,
            bpmnInspectorVisible: bpmnSessionInspectorVisible,
            markdownTextVisible: markdownSessionTextVisible,
            markdownInspectorVisible: markdownSessionInspectorVisible,
            swaggerTextVisible: swaggerSessionTextVisible,
            swaggerInspectorVisible: swaggerSessionInspectorVisible,
            sidebarWidth: Double(sidebarWidth),
            textSplitRatio: Double(textSplitRatio),
            verticalSplitRatio: Double(verticalSplitRatio),
            inspectorWidth: Double(inspectorWidth),
            canvasBackdrop: canvasBackdrop.rawValue,
            explorerViewMode: explorerViewMode.rawValue,
            explorerFileTypeFilter: explorerFileTypeFilter.rawValue,
            whiteboardTextVisible: whiteboardSessionTextVisible,
            whiteboardInspectorVisible: whiteboardSessionInspectorVisible,
            whiteboardSnapToGrid: whiteboardSnapToGrid,
            sqlDDLTextVisible: sqlDDLSessionTextVisible,
            sqlDDLInspectorVisible: sqlDDLSessionInspectorVisible,
            jsonDataTextVisible: jsonDataSessionTextVisible,
            jsonDataInspectorVisible: jsonDataSessionInspectorVisible,
            pgDockerConfig: pgDockerConfig,
            sqlConsoleSplitRatio: Double(sqlConsoleSplitRatio)
        )
        if let data = try? JSONEncoder().encode(prefs) {
            userDefaults.set(data, forKey: Self.windowLayoutDefaultsKey)
        }
    }

    private func restoreWindowLayoutPreferences() {
        guard let data = userDefaults.data(forKey: Self.windowLayoutDefaultsKey),
              let prefs = try? JSONDecoder().decode(WindowLayoutPreferences.self, from: data) else {
            return
        }
        if let placement = DiagramPlacement(rawValue: prefs.diagramPlacement) {
            diagramPlacement = placement
        }
        isSidebarVisible = prefs.isSidebarVisible
        if let tab = SidebarTab(rawValue: prefs.sidebarTab) {
            sidebarTab = tab
        }
        isDiagramVisible = prefs.isDiagramVisible
        plantUMLSessionTextVisible = prefs.plantUMLTextVisible
        plantUMLSessionInspectorVisible = prefs.plantUMLInspectorVisible
        bpmnSessionTextVisible = prefs.bpmnTextVisible
        bpmnSessionInspectorVisible = prefs.bpmnInspectorVisible
        markdownSessionTextVisible = prefs.markdownTextVisible
        markdownSessionInspectorVisible = prefs.markdownInspectorVisible
        swaggerSessionTextVisible = prefs.swaggerTextVisible
        swaggerSessionInspectorVisible = prefs.swaggerInspectorVisible

        isTextVisible = plantUMLSessionTextVisible
        isInspectorVisible = plantUMLSessionInspectorVisible
        if !isTextVisible && !isDiagramVisible && !isInspectorVisible {
            isDiagramVisible = true
        }

        if prefs.sidebarWidth.isFinite {
            sidebarWidth = CGFloat(min(max(prefs.sidebarWidth, 220), 500))
        }
        if prefs.textSplitRatio.isFinite {
            textSplitRatio = CGFloat(min(max(prefs.textSplitRatio, 0.15), 0.85))
        }
        if prefs.verticalSplitRatio.isFinite {
            verticalSplitRatio = CGFloat(min(max(prefs.verticalSplitRatio, 0.15), 0.85))
        }
        if prefs.inspectorWidth.isFinite {
            inspectorWidth = CGFloat(min(max(prefs.inspectorWidth, 250), 520))
        }
        if let backdrop = CanvasBackdrop(rawValue: prefs.canvasBackdrop) {
            canvasBackdrop = backdrop
        }
        if let viewModeRaw = prefs.explorerViewMode,
           let viewMode = ExplorerViewMode(rawValue: viewModeRaw) {
            explorerViewMode = viewMode
        }
        if let filterRaw = prefs.explorerFileTypeFilter,
           let filter = WorkspaceFileTypeFilter(rawValue: filterRaw) {
            explorerFileTypeFilter = filter
        }
        if let snap = prefs.whiteboardSnapToGrid {
            whiteboardSnapToGrid = snap
        }
        if let wbText = prefs.whiteboardTextVisible {
            whiteboardSessionTextVisible = wbText
        }
        if let wbInsp = prefs.whiteboardInspectorVisible {
            whiteboardSessionInspectorVisible = wbInsp
        }
        if let sqlText = prefs.sqlDDLTextVisible {
            sqlDDLSessionTextVisible = sqlText
        }
        if let sqlInsp = prefs.sqlDDLInspectorVisible {
            sqlDDLSessionInspectorVisible = sqlInsp
        }
        if let jsonText = prefs.jsonDataTextVisible {
            jsonDataSessionTextVisible = jsonText
        }
        if let jsonInsp = prefs.jsonDataInspectorVisible {
            jsonDataSessionInspectorVisible = jsonInsp
        }
        if let savedPG = prefs.pgDockerConfig {
            pgDockerConfig = savedPG
            pgSelectedDatabase = savedPG.database
        }
        if let ratio = prefs.sqlConsoleSplitRatio, ratio.isFinite {
            sqlConsoleSplitRatio = CGFloat(min(max(ratio, 0.2), 0.8))
        }
    }

    // MARK: - Helpers

    private static func migrateLegacyDefaultsIfNeeded(into defaults: UserDefaults) {
        let legacyDomain = UserDefaults(suiteName: legacyBundleIdentifier)
        let mappings: [(String, String)] = [
            (lastWorkspaceFolderDefaultsKey, legacyLastWorkspaceFolderDefaultsKey),
            (lastExpandedFoldersDefaultsKey, legacyLastExpandedFoldersDefaultsKey),
            (appearanceThemeDefaultsKey, legacyAppearanceThemeDefaultsKey)
        ]
        for (newKey, legacyKey) in mappings {
            if defaults.object(forKey: newKey) == nil {
                if let val = defaults.object(forKey: legacyKey) ?? legacyDomain?.object(forKey: legacyKey) {
                    defaults.set(val, forKey: newKey)
                }
            }
        }
    }

    func showTransientStatus(_ msg: String, isWarning: Bool = false) {
        statusIsWarning = isWarning
        statusMessage = msg
        statusClearTask?.cancel()
        let timeoutNs: UInt64 = isWarning ? 6_000_000_000 : 4_000_000_000
        statusClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: timeoutNs)
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
            self?.statusIsWarning = false
        }
    }

    func presentErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func allowedDiagramOpenTypes() -> [UTType] {
        let exts = Array(
            WorkspaceScanner.plantUMLExtensions
                .union(WorkspaceScanner.bpmnExtensions)
                .union(WorkspaceScanner.whiteboardExtensions)
                .union(WorkspaceScanner.sqlDDLExtensions)
                .union(WorkspaceScanner.jsonDataExtensions)
                .union(WorkspaceScanner.markdownExtensions)
        ) + ["xml", "log"]
        var types = exts.compactMap { UTType(filenameExtension: $0) }
        types.append(contentsOf: [.xml, .json, .plainText])
        return types
    }

    private func allowedCreatableFileTypes() -> [UTType] {
        let exts = Array(
            WorkspaceScanner.plantUMLExtensions
                .union(WorkspaceScanner.bpmnExtensions)
                .union(WorkspaceScanner.whiteboardExtensions)
                .union(WorkspaceScanner.sqlDDLExtensions)
                .union(WorkspaceScanner.jsonDataExtensions)
                .union(WorkspaceScanner.markdownExtensions)
        )
        var types = exts.compactMap { UTType(filenameExtension: $0) }
        types.append(contentsOf: [.plainText, .xml])
        return types
    }

    private func allowedSaveTypes(for mode: DiagramDocumentMode) -> [UTType] {
        switch mode {
        case .bpmn:
            var types = Array(WorkspaceScanner.bpmnExtensions).compactMap { UTType(filenameExtension: $0) }
            types.append(contentsOf: [.xml, .plainText])
            return types
        case .mermaid:
            var types = Array(MermaidSupport.extensions).compactMap { UTType(filenameExtension: $0) }
            types.append(.plainText)
            return types
        case .likeC4:
            var types = Array(LikeC4Support.extensions).compactMap { UTType(filenameExtension: $0) }
            types.append(.plainText)
            return types
        case .whiteboard:
            var types = Array(WorkspaceScanner.whiteboardExtensions).compactMap { UTType(filenameExtension: $0) }
            types.append(contentsOf: [.xml, .plainText])
            return types
        case .sqlDDL:
            var types = Array(WorkspaceScanner.sqlDDLExtensions).compactMap { UTType(filenameExtension: $0) }
            types.append(.plainText)
            return types
        case .markdown:
            var types = Array(WorkspaceScanner.markdownExtensions).compactMap { UTType(filenameExtension: $0) }
            types.append(.plainText)
            return types
        case .swagger:
            var types = ["json", "yaml", "yml"].compactMap { UTType(filenameExtension: $0) }
            types.append(contentsOf: [.json, .plainText])
            return types
        case .jsonData:
            var types = Array(WorkspaceScanner.jsonDataExtensions).compactMap { UTType(filenameExtension: $0) }
            types.append(contentsOf: [.json, .plainText])
            return types
        case .plantUML:
            return allowedPlantUMLTypes()
        }
    }

    private func allowedPlantUMLTypes() -> [UTType] {
        let exts = ["puml", "plantuml", "iuml", "wsd", "pu"]
        var types = exts.compactMap { UTType(filenameExtension: $0) }
        types.append(.plainText)
        return types
    }
}
