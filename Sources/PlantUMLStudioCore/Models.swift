import Foundation

public enum LayoutDirection: String, CaseIterable, Sendable, Equatable, Identifiable {
    case defaultDirection = "Default"
    case topToBottom = "Top → Bottom"
    case leftToRight = "Left → Right"

    public var id: String { rawValue }
}

public enum LineRoutingType: String, CaseIterable, Sendable, Equatable, Identifiable {
    case curvedDefault = "Curved"
    case orthogonal = "Orthogonal"
    case polyline = "Polyline"

    public var id: String { rawValue }
}

public struct DiagramParameters: Sendable, Equatable {
    // Dimensions & Layout
    public var targetWidth: Int?
    public var targetHeight: Int?
    public var scaleFactor: Double?
    public var direction: LayoutDirection = .defaultDirection
    public var lineType: LineRoutingType = .curvedDefault
    public var nodeSpacing: Int?
    public var rankSpacing: Int?
    public var padding: Int?

    // Theme & Effects
    public var theme: String?
    public var shadowing: Bool?
    public var monochrome: Bool?
    public var handwritten: Bool?

    // Colors & Typography (uppercase #RRGGBB)
    public var canvasBackgroundColor: String?
    public var elementBackgroundColor: String?
    public var elementBorderColor: String?
    public var elementBorderThickness: Double?
    public var roundCorner: Int?
    public var fontName: String?
    public var fontSize: Int?
    public var fontColor: String?
    public var arrowColor: String?
    public var arrowThickness: Double?

    public init() {}

    public var hasAnyCustomValue: Bool {
        targetWidth != nil
            || targetHeight != nil
            || scaleFactor != nil
            || direction != .defaultDirection
            || lineType != .curvedDefault
            || nodeSpacing != nil
            || rankSpacing != nil
            || padding != nil
            || (theme != nil && !theme!.isEmpty)
            || shadowing != nil
            || monochrome != nil
            || handwritten != nil
            || canvasBackgroundColor != nil
            || elementBackgroundColor != nil
            || elementBorderColor != nil
            || elementBorderThickness != nil
            || roundCorner != nil
            || (fontName != nil && !fontName!.isEmpty)
            || fontSize != nil
            || fontColor != nil
            || arrowColor != nil
            || arrowThickness != nil
    }
}

public struct DiagramSyntaxError: Sendable, Equatable {
    public let line: Int
    public let message: String

    public init(line: Int, message: String) {
        self.line = line
        self.message = message
    }
}

public struct RenderResult: Sendable, Equatable {
    public let svgData: Data
    public let svgString: String
    public let diagramWidth: Int
    public let diagramHeight: Int
    public let diagramDescription: String?
    public let syntaxError: DiagramSyntaxError?
    public let renderDurationMs: Int

    public init(
        svgData: Data,
        svgString: String,
        diagramWidth: Int,
        diagramHeight: Int,
        diagramDescription: String?,
        syntaxError: DiagramSyntaxError?,
        renderDurationMs: Int
    ) {
        self.svgData = svgData
        self.svgString = svgString
        self.diagramWidth = diagramWidth
        self.diagramHeight = diagramHeight
        self.diagramDescription = diagramDescription
        self.syntaxError = syntaxError
        self.renderDurationMs = renderDurationMs
    }
}

public enum JPEGSizingMode: Sendable, Equatable {
    case scaleMultiplier(Double)
    case customPixelWidth(Int)
}

public struct JPEGExportOptions: Sendable, Equatable {
    public var sizingMode: JPEGSizingMode
    public var quality: Double
    public var backgroundColorHex: String

    public init(
        sizingMode: JPEGSizingMode = .scaleMultiplier(3.0),
        quality: Double = 0.95,
        backgroundColorHex: String = "#FFFFFF"
    ) {
        self.sizingMode = sizingMode
        self.quality = quality
        self.backgroundColorHex = backgroundColorHex
    }
}

public struct JPEGExportResult: Sendable, Equatable {
    public let jpegData: Data
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let effectiveDPI: Int

    public init(jpegData: Data, pixelWidth: Int, pixelHeight: Int, effectiveDPI: Int) {
        self.jpegData = jpegData
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.effectiveDPI = effectiveDPI
    }
}

public enum PlantUMLCatalog {
    public static let availableThemes: [String] = [
        "plain", "cerulean", "cerulean-outline", "blueprint", "carbon-gray",
        "aws-orange", "black-knight", "bluegray", "cloudscape-design",
        "crt-amber", "crt-green", "cyborg", "hacker", "lightgray", "mars",
        "materia", "metal", "mimeograph", "minty", "mono",
        "reddress-darkblue", "sandstone", "silver", "sketchy",
        "sketchy-outline", "spacelab", "superhero", "toy", "united", "vibrant"
    ]

    public static let availableFonts: [String] = [
        "Helvetica Neue",
        "SF Pro Display",
        "Menlo",
        "Georgia",
        "Arial",
        "Courier New",
        "Avenir Next"
    ]
}

public struct StarterTemplate: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let code: String

    public init(id: String, name: String, subtitle: String, code: String) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.code = code
    }

    public static let all: [StarterTemplate] = [
        StarterTemplate(
            id: "sequence",
            name: "Sequence Diagram — Auth & Token Flow",
            subtitle: "API Gateway, Auth Service, and Redis Session Store",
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
"""
        ),
        StarterTemplate(
            id: "architecture",
            name: "Component Architecture — Event Platform",
            subtitle: "Microservices, Kafka Broker, and Read Projections",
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
"""
        ),
        StarterTemplate(
            id: "class",
            name: "Class Diagram — Domain Model",
            subtitle: "Aggregates, Value Objects, and Repositories",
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
"""
        ),
        StarterTemplate(
            id: "state",
            name: "State Machine — Payment Lifecycle",
            subtitle: "Authorization, Capture, Settlement & Refund Transitions",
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
"""
        ),
        StarterTemplate(
            id: "activity",
            name: "Activity Flow — Deployment Pipeline",
            subtitle: "CI/CD build, test, approval gate, and canary rollout",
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
"""
        ),
        StarterTemplate(
            id: "mindmap",
            name: "MindMap — System Design Checklist",
            subtitle: "Reliability, observability, security, and scaling pillars",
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
"""
        )
    ]
}
