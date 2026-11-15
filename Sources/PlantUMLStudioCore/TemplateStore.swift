import Foundation

public enum DiagramKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case sequence = "Sequence"
    case er = "ER Diagram"
    case classDiagram = "Class"
    case component = "Component"
    case activity = "Activity"
    case state = "State"
    case useCase = "Use Case"
    case deployment = "Deployment"
    case mindmap = "MindMap"
    case wbs = "WBS"
    case custom = "Custom"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .sequence: return "arrow.left.and.right"
        case .er: return "tablecells"
        case .classDiagram: return "square.split.bottomrightquarter"
        case .component: return "shippingbox"
        case .activity: return "arrow.triangle.branch"
        case .state: return "circle.hexagongrid"
        case .useCase: return "person.2"
        case .deployment: return "server.rack"
        case .mindmap: return "list.bullet.indent"
        case .wbs: return "rectangle.3.group"
        case .custom: return "doc.text"
        }
    }

    public var suggestedFileStem: String {
        switch self {
        case .sequence: return "sequence"
        case .er: return "er-diagram"
        case .classDiagram: return "class-diagram"
        case .component: return "component-diagram"
        case .activity: return "activity-flow"
        case .state: return "state-machine"
        case .useCase: return "use-case"
        case .deployment: return "deployment"
        case .mindmap: return "mindmap"
        case .wbs: return "wbs"
        case .custom: return "diagram"
        }
    }
}

public struct DiagramTemplate: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var kind: DiagramKind
    public var code: String
    public var isBuiltIn: Bool

    public init(id: String, name: String, kind: DiagramKind, code: String, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.kind = kind
        self.code = code
        self.isBuiltIn = isBuiltIn
    }
}

public final class TemplateStore: Sendable {
    public struct BuiltInOverride: Codable, Sendable, Equatable {
        public var name: String
        public var kind: DiagramKind
        public var code: String

        public init(name: String, kind: DiagramKind, code: String) {
            self.name = name
            self.kind = kind
            self.code = code
        }
    }

    private struct PersistedCatalog: Codable, Sendable, Equatable {
        var builtInOverrides: [String: BuiltInOverride] = [:]
        var customTemplates: [DiagramTemplate] = []
    }

    public let storageURL: URL

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.storageURL = appSupport
                .appendingPathComponent("PlantUMLStudio", isDirectory: true)
                .appendingPathComponent("templates.json", isDirectory: false)
        }
    }

    public static let blankTemplateCode = """
    @startuml

    @enduml
    """

    public static let factoryBuiltIns: [DiagramTemplate] = [
        DiagramTemplate(
            id: "sequence",
            name: "Sequence",
            kind: .sequence,
            code: """
            @startuml
            title OAuth2 Token Exchange & Session Creation

            actor "Client App" as Client
            participant "API Gateway" as GW
            participant "Auth Service" as Auth
            database "Session Store" as Redis

            Client -> GW : POST /oauth/token (code, verifier)
            activate GW
            GW -> Auth : Verify PKCE & Authorization Code
            activate Auth
            Auth -> Redis : GET auth_code:{code}
            Redis --> Auth : user_id, scope
            alt Code valid
                Auth -> Redis : SET session:{id} (TTL 3600s)
                Auth --> GW : 200 OK (access_token, refresh_token)
                GW --> Client : 200 OK + Tokens
            else Code expired or invalid
                Auth --> GW : 401 Unauthorized
                GW --> Client : 401 Invalid Grant
            end
            deactivate Auth
            deactivate GW
            @enduml
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "er",
            name: "ER Diagram",
            kind: .er,
            code: """
            @startuml
            title E-Commerce Relational Schema
            hide circle
            skinparam linetype ortho

            entity "users" as users {
              * id : uuid <<PK>>
              --
              * email : varchar(255) <<UK>>
              full_name : varchar(120)
              created_at : timestamptz
            }

            entity "accounts" as accounts {
              * id : uuid <<PK>>
              --
              * user_id : uuid <<FK>>
              currency : char(3)
              balance_minor : bigint
            }

            entity "orders" as orders {
              * id : uuid <<PK>>
              --
              * account_id : uuid <<FK>>
              status : varchar(32)
              total_minor : bigint
              created_at : timestamptz
            }

            entity "order_items" as order_items {
              * id : uuid <<PK>>
              --
              * order_id : uuid <<FK>>
              sku : varchar(64)
              quantity : int
              unit_price_minor : bigint
            }

            users ||--o{ accounts : owns
            accounts ||--o{ orders : places
            orders ||--|{ order_items : contains
            @enduml
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "class",
            name: "Class",
            kind: .classDiagram,
            code: """
            @startuml
            title Order Aggregate Domain Model

            interface OrderRepository {
              +findById(id: UUID): Order
              +save(order: Order): void
            }

            class Order {
              +id: UUID
              +status: OrderStatus
              +totalAmount: Money
              +confirm(): void
              +cancel(reason: String): void
            }

            class OrderLine {
              +sku: String
              +quantity: Int
              +unitPrice: Money
            }

            class Money <<ValueObject>> {
              +amount: Decimal
              +currency: String
            }

            enum OrderStatus {
              DRAFT
              CONFIRMED
              SHIPPED
              CANCELLED
            }

            Order *-- "1..*" OrderLine : contains
            Order --> OrderStatus
            Order ..> Money
            OrderRepository ..> Order : manages
            @enduml
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "component",
            name: "Component",
            kind: .component,
            code: """
            @startuml
            title Event-Driven Order Processing

            package "Edge Layer" {
              component "Web & Mobile BFF" as BFF
              component "API Gateway" as Gateway
            }

            package "Core Services" {
              component "Order Service" as Orders
              component "Payment Service" as Payments
              component "Notification Worker" as Notifier
            }

            queue "Kafka Event Bus" as Kafka
            database "Orders DB" as OrdersDB
            database "Ledger DB" as LedgerDB

            BFF --> Gateway
            Gateway --> Orders : REST / gRPC
            Gateway --> Payments : REST / gRPC
            Orders --> OrdersDB : Persist state
            Payments --> LedgerDB : Double-entry write
            Orders ..> Kafka : OrderCreated
            Payments ..> Kafka : PaymentSettled
            Kafka ..> Notifier : Consume events
            @enduml
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "activity",
            name: "Activity",
            kind: .activity,
            code: """
            @startuml
            title Production Release Pipeline

            start
            :Checkout & Build Artifacts;
            fork
              :Run Unit & Contract Tests;
            fork again
              :Run Security & SAST Scan;
            end fork

            if (All Checks Green?) then (yes)
              :Publish Container Image;
              :Deploy to Staging;
              if (Canary Metrics Healthy?) then (yes)
                :Promote 100% Production Traffic;
              else (no)
                :Rollback Canary Deployment;
                stop
              endif
            else (no)
              :Notify Author in Slack;
              stop
            endif
            stop
            @enduml
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "state",
            name: "State",
            kind: .state,
            code: """
            @startuml
            title Payment Transaction State Machine

            [*] --> Initiated : createPayment()
            Initiated --> Authorized : 3DS verified
            Initiated --> Failed : validation error

            Authorized --> Captured : capture()
            Authorized --> Voided : cancelBeforeCapture()

            Captured --> Settled : clearingBatchComplete
            Captured --> Refunded : fullRefund()

            Settled --> Refunded : chargebackOrRefund()
            Failed --> [*]
            Voided --> [*]
            Refunded --> [*]
            @enduml
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "usecase",
            name: "Use Case",
            kind: .useCase,
            code: """
            @startuml
            title Checkout Platform Use Cases
            left to right direction

            actor "Customer" as Customer
            actor "Operations Admin" as Admin
            actor "Payment Gateway" as PSP

            rectangle "Checkout Platform" {
              usecase "Browse Catalog" as UC1
              usecase "Place Order" as UC2
              usecase "Verify Identity (3DS)" as UC3
              usecase "Apply Promo Code" as UC4
              usecase "Issue Refund" as UC5
            }

            Customer --> UC1
            Customer --> UC2
            UC2 .> UC3 : <<include>>
            UC4 .> UC2 : <<extend>>
            UC3 --> PSP
            Admin --> UC5
            UC5 --> PSP
            @enduml
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "deployment",
            name: "Deployment",
            kind: .deployment,
            code: """
            @startuml
            title Production Cloud Deployment

            node "Cloudflare Edge" as Edge {
              artifact "TLS + WAF" as WAF
            }

            cloud "AWS VPC" {
              node "Kubernetes Cluster" as K8s {
                artifact "api-gateway:v2.4" as APIGW
                artifact "billing-worker:v1.9" as Worker
              }
              database "Primary RDS" as RDS
              storage "S3 Audit Bucket" as S3
            }

            WAF --> APIGW : mTLS
            APIGW --> Worker : gRPC
            APIGW --> RDS : Read / Write
            Worker --> RDS : Transactions
            Worker --> S3 : Daily Exports
            @enduml
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "mindmap",
            name: "MindMap",
            kind: .mindmap,
            code: """
            @startmindmap
            * System Architecture Review
            ** Reliability
            *** Idempotency Keys
            *** Circuit Breakers
            *** Graceful Degradation
            ** Data & Storage
            *** Read Replicas
            *** Partitioning Strategy
            *** Backup & Point-in-Time Recovery
            ** Observability
            *** Structured Logs
            *** Distributed Tracing
            *** SLO / Error Budget Alerts
            ** Security
            *** Mutual TLS
            *** Least-Privilege IAM
            *** Secret Rotation
            @endmindmap
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "wbs",
            name: "WBS",
            kind: .wbs,
            code: """
            @startwbs
            * Platform Launch
            ** Architecture & Contracts
            *** API OpenAPI Specs
            *** Kafka Event Schemas
            *** ER Data Modeling
            ** Core Implementation
            *** Auth & Sessions
            *** Order Orchestrator
            *** Ledger Settlement
            ** Verification & Rollout
            *** Load & Chaos Testing
            *** Canary Dashboards
            @endwbs
            """,
            isBuiltIn: true
        )
    ]

    public func loadTemplates() -> [DiagramTemplate] {
        let catalog = readCatalog()
        let builtIns: [DiagramTemplate] = Self.factoryBuiltIns.map { factory in
            if let override = catalog.builtInOverrides[factory.id] {
                return DiagramTemplate(
                    id: factory.id,
                    name: override.name,
                    kind: override.kind,
                    code: override.code,
                    isBuiltIn: true
                )
            }
            return factory
        }
        let customs = catalog.customTemplates.map { tpl in
            var copy = tpl
            copy.isBuiltIn = false
            return copy
        }
        return builtIns + customs
    }

    public func isBuiltInCustomized(id: String) -> Bool {
        let catalog = readCatalog()
        return catalog.builtInOverrides[id] != nil
    }

    public func factoryTemplate(forID id: String) -> DiagramTemplate? {
        Self.factoryBuiltIns.first(where: { $0.id == id })
    }

    public func saveTemplate(_ template: DiagramTemplate) {
        var catalog = readCatalog()
        let cleanedName = template.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanedName.isEmpty ? template.kind.rawValue : cleanedName

        if template.isBuiltIn, let factory = factoryTemplate(forID: template.id) {
            if finalName == factory.name && template.kind == factory.kind && template.code == factory.code {
                catalog.builtInOverrides.removeValue(forKey: factory.id)
            } else {
                catalog.builtInOverrides[factory.id] = BuiltInOverride(
                    name: finalName,
                    kind: template.kind,
                    code: template.code
                )
            }
        } else {
            var stored = DiagramTemplate(
                id: template.id,
                name: finalName,
                kind: template.kind,
                code: template.code,
                isBuiltIn: false
            )
            if let idx = catalog.customTemplates.firstIndex(where: { $0.id == stored.id }) {
                catalog.customTemplates[idx] = stored
            } else {
                stored.isBuiltIn = false
                catalog.customTemplates.append(stored)
            }
        }
        writeCatalog(catalog)
    }

    @discardableResult
    public func createCustomTemplate(name: String, kind: DiagramKind, code: String) -> DiagramTemplate {
        var catalog = readCatalog()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? "Untitled Template" : trimmed
        let newTemplate = DiagramTemplate(
            id: "custom-\(UUID().uuidString)",
            name: resolvedName,
            kind: kind,
            code: code,
            isBuiltIn: false
        )
        catalog.customTemplates.append(newTemplate)
        writeCatalog(catalog)
        return newTemplate
    }

    @discardableResult
    public func resetBuiltInTemplate(id: String) -> DiagramTemplate? {
        var catalog = readCatalog()
        catalog.builtInOverrides.removeValue(forKey: id)
        writeCatalog(catalog)
        return factoryTemplate(forID: id)
    }

    public func deleteCustomTemplate(id: String) {
        var catalog = readCatalog()
        catalog.customTemplates.removeAll { $0.id == id }
        writeCatalog(catalog)
    }

    // MARK: - Persistence Helpers

    private func readCatalog() -> PersistedCatalog {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode(PersistedCatalog.self, from: data) else {
            return PersistedCatalog()
        }
        return decoded
    }

    private func writeCatalog(_ catalog: PersistedCatalog) {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(catalog) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
