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
    case bpmn = "BPMN 2.0"
    case mermaid = "Mermaid"
    case likeC4 = "LikeC4"
    case whiteboard = "Whiteboard"
    case sqlDDL = "SQL DDL"
    case dbml = "DBML"
    case markdown = "Markdown"
    case jsonData = "JSON / Data"
    case httpRequest = "HTTP / JSON"
    case custom = "Custom"

    public var id: String { rawValue }

    public var documentMode: DiagramDocumentMode {
        switch self {
        case .bpmn: return .bpmn
        case .mermaid: return .mermaid
        case .likeC4: return .likeC4
        case .whiteboard: return .whiteboard
        case .sqlDDL, .dbml: return .sqlDDL
        case .markdown: return .markdown
        case .jsonData, .httpRequest: return .jsonData
        default: return .plantUML
        }
    }

    public var fileExtension: String {
        switch self {
        case .bpmn: return "bpmn"
        case .mermaid: return "mmd"
        case .likeC4: return "c4"
        case .whiteboard: return "drawio"
        case .sqlDDL: return "sql"
        case .dbml: return "dbml"
        case .markdown: return "md"
        case .jsonData: return "json"
        case .httpRequest: return "http"
        default: return "puml"
        }
    }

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
        case .bpmn: return "rectangle.connected.to.line.below"
        case .mermaid: return "waveform.path.ecg"
        case .likeC4: return "cube.transparent"
        case .whiteboard: return "square.on.circle"
        case .sqlDDL: return "cylinder.split.1x2"
        case .dbml: return "tablecells.badge.ellipsis"
        case .markdown: return "doc.richtext"
        case .jsonData: return "curlybraces"
        case .httpRequest: return "network"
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
        case .bpmn: return "bpmn-process"
        case .mermaid: return "flowchart"
        case .likeC4: return "architecture"
        case .whiteboard: return "whiteboard"
        case .sqlDDL: return "schema"
        case .dbml: return "schema"
        case .markdown: return "document"
        case .jsonData: return "data"
        case .httpRequest: return "requests"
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
    private let legacyStorageURL: URL?

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
            self.legacyStorageURL = nil
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.storageURL = appSupport
                .appendingPathComponent("Topograph", isDirectory: true)
                .appendingPathComponent("templates.json", isDirectory: false)
            self.legacyStorageURL = appSupport
                .appendingPathComponent("PlantUMLStudio", isDirectory: true)
                .appendingPathComponent("templates.json", isDirectory: false)
        }
    }

    public static let blankTemplateCode = """
    @startuml

    @enduml
    """

    public static let blankMarkdownTemplateCode = """
    # Untitled Document

    Write your notes or specification here.
    """

    public static let blankBPMNTemplateCode = """
    <?xml version="1.0" encoding="UTF-8"?>
    <bpmn:definitions xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                      xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL"
                      xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI"
                      xmlns:dc="http://www.omg.org/spec/DD/20100524/DC"
                      id="Definitions_1"
                      targetNamespace="http://bpmn.io/schema/bpmn">
      <bpmn:process id="Process_1" isExecutable="false">
        <bpmn:startEvent id="StartEvent_1" name="Start" />
      </bpmn:process>
      <bpmndi:BPMNDiagram id="BPMNDiagram_1">
        <bpmndi:BPMNPlane id="BPMNPlane_1" bpmnElement="Process_1">
          <bpmndi:BPMNShape id="_BPMNShape_StartEvent_1" bpmnElement="StartEvent_1">
            <dc:Bounds x="180" y="160" width="36" height="36" />
            <bpmndi:BPMNLabel>
              <dc:Bounds x="186" y="203" width="24" height="14" />
            </bpmndi:BPMNLabel>
          </bpmndi:BPMNShape>
        </bpmndi:BPMNPlane>
      </bpmndi:BPMNDiagram>
    </bpmn:definitions>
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
        ),
        DiagramTemplate(
            id: "bpmn-process",
            name: "BPMN Process",
            kind: .bpmn,
            code: """
            <?xml version="1.0" encoding="UTF-8"?>
            <bpmn:definitions xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                              xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL"
                              xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI"
                              xmlns:dc="http://www.omg.org/spec/DD/20100524/DC"
                              xmlns:di="http://www.omg.org/spec/DD/20100524/DI"
                              id="Definitions_OrderApproval"
                              targetNamespace="http://bpmn.io/schema/bpmn">
              <bpmn:process id="Process_OrderApproval" name="Order Approval" isExecutable="false">
                <bpmn:startEvent id="StartEvent_1" name="Order Received">
                  <bpmn:outgoing>Flow_1</bpmn:outgoing>
                </bpmn:startEvent>
                <bpmn:userTask id="Activity_ReviewOrder" name="Review Order">
                  <bpmn:incoming>Flow_1</bpmn:incoming>
                  <bpmn:outgoing>Flow_2</bpmn:outgoing>
                </bpmn:userTask>
                <bpmn:exclusiveGateway id="Gateway_Approved" name="Approved?">
                  <bpmn:incoming>Flow_2</bpmn:incoming>
                  <bpmn:outgoing>Flow_Yes</bpmn:outgoing>
                  <bpmn:outgoing>Flow_No</bpmn:outgoing>
                </bpmn:exclusiveGateway>
                <bpmn:serviceTask id="Activity_FulfillOrder" name="Fulfill Order">
                  <bpmn:incoming>Flow_Yes</bpmn:incoming>
                  <bpmn:outgoing>Flow_3</bpmn:outgoing>
                </bpmn:serviceTask>
                <bpmn:sendTask id="Activity_NotifyRejection" name="Notify Rejection">
                  <bpmn:incoming>Flow_No</bpmn:incoming>
                  <bpmn:outgoing>Flow_4</bpmn:outgoing>
                </bpmn:sendTask>
                <bpmn:endEvent id="Event_Completed" name="Order Completed">
                  <bpmn:incoming>Flow_3</bpmn:incoming>
                </bpmn:endEvent>
                <bpmn:endEvent id="Event_Rejected" name="Order Rejected">
                  <bpmn:incoming>Flow_4</bpmn:incoming>
                </bpmn:endEvent>
                <bpmn:sequenceFlow id="Flow_1" sourceRef="StartEvent_1" targetRef="Activity_ReviewOrder" />
                <bpmn:sequenceFlow id="Flow_2" sourceRef="Activity_ReviewOrder" targetRef="Gateway_Approved" />
                <bpmn:sequenceFlow id="Flow_Yes" name="Yes" sourceRef="Gateway_Approved" targetRef="Activity_FulfillOrder" />
                <bpmn:sequenceFlow id="Flow_No" name="No" sourceRef="Gateway_Approved" targetRef="Activity_NotifyRejection" />
                <bpmn:sequenceFlow id="Flow_3" sourceRef="Activity_FulfillOrder" targetRef="Event_Completed" />
                <bpmn:sequenceFlow id="Flow_4" sourceRef="Activity_NotifyRejection" targetRef="Event_Rejected" />
              </bpmn:process>
              <bpmndi:BPMNDiagram id="BPMNDiagram_1">
                <bpmndi:BPMNPlane id="BPMNPlane_1" bpmnElement="Process_OrderApproval">
                  <bpmndi:BPMNShape id="Shape_StartEvent_1" bpmnElement="StartEvent_1">
                    <dc:Bounds x="160" y="162" width="36" height="36" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="139" y="205" width="78" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_ReviewOrder" bpmnElement="Activity_ReviewOrder">
                    <dc:Bounds x="250" y="140" width="100" height="80" />
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_Gateway_Approved" bpmnElement="Gateway_Approved" isMarkerVisible="true">
                    <dc:Bounds x="405" y="155" width="50" height="50" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="403" y="125" width="54" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_FulfillOrder" bpmnElement="Activity_FulfillOrder">
                    <dc:Bounds x="515" y="140" width="100" height="80" />
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_NotifyRejection" bpmnElement="Activity_NotifyRejection">
                    <dc:Bounds x="515" y="260" width="100" height="80" />
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_Event_Completed" bpmnElement="Event_Completed">
                    <dc:Bounds x="672" y="162" width="36" height="36" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="648" y="205" width="84" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_Event_Rejected" bpmnElement="Event_Rejected">
                    <dc:Bounds x="672" y="282" width="36" height="36" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="652" y="325" width="76" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNEdge id="Edge_Flow_1" bpmnElement="Flow_1">
                    <di:waypoint x="196" y="180" />
                    <di:waypoint x="250" y="180" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_2" bpmnElement="Flow_2">
                    <di:waypoint x="350" y="180" />
                    <di:waypoint x="405" y="180" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_Yes" bpmnElement="Flow_Yes">
                    <di:waypoint x="455" y="180" />
                    <di:waypoint x="515" y="180" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="476" y="162" width="18" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_No" bpmnElement="Flow_No">
                    <di:waypoint x="430" y="205" />
                    <di:waypoint x="430" y="300" />
                    <di:waypoint x="515" y="300" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="438" y="250" width="15" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_3" bpmnElement="Flow_3">
                    <di:waypoint x="615" y="180" />
                    <di:waypoint x="672" y="180" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_4" bpmnElement="Flow_4">
                    <di:waypoint x="615" y="300" />
                    <di:waypoint x="672" y="300" />
                  </bpmndi:BPMNEdge>
                </bpmndi:BPMNPlane>
              </bpmndi:BPMNDiagram>
            </bpmn:definitions>
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "bpmn-collaboration",
            name: "BPMN Collaboration",
            kind: .bpmn,
            code: """
            <?xml version="1.0" encoding="UTF-8"?>
            <bpmn:definitions xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                              xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL"
                              xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI"
                              xmlns:dc="http://www.omg.org/spec/DD/20100524/DC"
                              xmlns:di="http://www.omg.org/spec/DD/20100524/DI"
                              id="Definitions_Collaboration"
                              targetNamespace="http://bpmn.io/schema/bpmn">
              <bpmn:collaboration id="Collaboration_1">
                <bpmn:participant id="Participant_Customer" name="Customer" processRef="Process_Customer" />
                <bpmn:participant id="Participant_Support" name="Support Service" processRef="Process_Support" />
                <bpmn:messageFlow id="MessageFlow_Request" name="Ticket" sourceRef="Task_SubmitTicket" targetRef="StartEvent_TicketReceived" />
                <bpmn:messageFlow id="MessageFlow_Reply" name="Resolution" sourceRef="Task_SendResolution" targetRef="Event_ResolutionReceived" />
              </bpmn:collaboration>
              <bpmn:process id="Process_Customer" isExecutable="false">
                <bpmn:startEvent id="StartEvent_NeedHelp" name="Issue Found">
                  <bpmn:outgoing>Flow_C1</bpmn:outgoing>
                </bpmn:startEvent>
                <bpmn:sendTask id="Task_SubmitTicket" name="Submit Ticket">
                  <bpmn:incoming>Flow_C1</bpmn:incoming>
                  <bpmn:outgoing>Flow_C2</bpmn:outgoing>
                </bpmn:sendTask>
                <bpmn:intermediateCatchEvent id="Event_ResolutionReceived" name="Resolution Received">
                  <bpmn:incoming>Flow_C2</bpmn:incoming>
                  <bpmn:outgoing>Flow_C3</bpmn:outgoing>
                  <bpmn:messageEventDefinition id="MessageEventDef_Reply" />
                </bpmn:intermediateCatchEvent>
                <bpmn:endEvent id="EndEvent_Closed" name="Closed">
                  <bpmn:incoming>Flow_C3</bpmn:incoming>
                </bpmn:endEvent>
                <bpmn:sequenceFlow id="Flow_C1" sourceRef="StartEvent_NeedHelp" targetRef="Task_SubmitTicket" />
                <bpmn:sequenceFlow id="Flow_C2" sourceRef="Task_SubmitTicket" targetRef="Event_ResolutionReceived" />
                <bpmn:sequenceFlow id="Flow_C3" sourceRef="Event_ResolutionReceived" targetRef="EndEvent_Closed" />
              </bpmn:process>
              <bpmn:process id="Process_Support" isExecutable="false">
                <bpmn:startEvent id="StartEvent_TicketReceived" name="Ticket Received">
                  <bpmn:outgoing>Flow_S1</bpmn:outgoing>
                  <bpmn:messageEventDefinition id="MessageEventDef_Req" />
                </bpmn:startEvent>
                <bpmn:userTask id="Task_Investigate" name="Investigate Issue">
                  <bpmn:incoming>Flow_S1</bpmn:incoming>
                  <bpmn:outgoing>Flow_S2</bpmn:outgoing>
                </bpmn:userTask>
                <bpmn:sendTask id="Task_SendResolution" name="Send Resolution">
                  <bpmn:incoming>Flow_S2</bpmn:incoming>
                  <bpmn:outgoing>Flow_S3</bpmn:outgoing>
                </bpmn:sendTask>
                <bpmn:endEvent id="EndEvent_Resolved" name="Done">
                  <bpmn:incoming>Flow_S3</bpmn:incoming>
                </bpmn:endEvent>
                <bpmn:sequenceFlow id="Flow_S1" sourceRef="StartEvent_TicketReceived" targetRef="Task_Investigate" />
                <bpmn:sequenceFlow id="Flow_S2" sourceRef="Task_Investigate" targetRef="Task_SendResolution" />
                <bpmn:sequenceFlow id="Flow_S3" sourceRef="Task_SendResolution" targetRef="EndEvent_Resolved" />
              </bpmn:process>
              <bpmndi:BPMNDiagram id="BPMNDiagram_Collab">
                <bpmndi:BPMNPlane id="BPMNPlane_Collab" bpmnElement="Collaboration_1">
                  <bpmndi:BPMNShape id="Shape_Participant_Customer" bpmnElement="Participant_Customer" isHorizontal="true">
                    <dc:Bounds x="120" y="80" width="600" height="160" />
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_StartEvent_NeedHelp" bpmnElement="StartEvent_NeedHelp">
                    <dc:Bounds x="182" y="142" width="36" height="36" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="170" y="185" width="61" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_Task_SubmitTicket" bpmnElement="Task_SubmitTicket">
                    <dc:Bounds x="270" y="120" width="100" height="80" />
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_Event_ResolutionReceived" bpmnElement="Event_ResolutionReceived">
                    <dc:Bounds x="522" y="142" width="36" height="36" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="514" y="105" width="52" height="27" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_EndEvent_Closed" bpmnElement="EndEvent_Closed">
                    <dc:Bounds x="622" y="142" width="36" height="36" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="623" y="185" width="35" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNEdge id="Edge_Flow_C1" bpmnElement="Flow_C1">
                    <di:waypoint x="218" y="160" />
                    <di:waypoint x="270" y="160" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_C2" bpmnElement="Flow_C2">
                    <di:waypoint x="370" y="160" />
                    <di:waypoint x="522" y="160" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_C3" bpmnElement="Flow_C3">
                    <di:waypoint x="558" y="160" />
                    <di:waypoint x="622" y="160" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNShape id="Shape_Participant_Support" bpmnElement="Participant_Support" isHorizontal="true">
                    <dc:Bounds x="120" y="290" width="600" height="160" />
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_StartEvent_TicketReceived" bpmnElement="StartEvent_TicketReceived">
                    <dc:Bounds x="302" y="352" width="36" height="36" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="281" y="395" width="78" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_Task_Investigate" bpmnElement="Task_Investigate">
                    <dc:Bounds x="380" y="330" width="100" height="80" />
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_Task_SendResolution" bpmnElement="Task_SendResolution">
                    <dc:Bounds x="510" y="330" width="100" height="80" />
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNShape id="Shape_EndEvent_Resolved" bpmnElement="EndEvent_Resolved">
                    <dc:Bounds x="652" y="352" width="36" height="36" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="657" y="395" width="27" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNShape>
                  <bpmndi:BPMNEdge id="Edge_Flow_S1" bpmnElement="Flow_S1">
                    <di:waypoint x="338" y="370" />
                    <di:waypoint x="380" y="370" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_S2" bpmnElement="Flow_S2">
                    <di:waypoint x="480" y="370" />
                    <di:waypoint x="510" y="370" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_Flow_S3" bpmnElement="Flow_S3">
                    <di:waypoint x="610" y="370" />
                    <di:waypoint x="652" y="370" />
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_MessageFlow_Request" bpmnElement="MessageFlow_Request">
                    <di:waypoint x="320" y="200" />
                    <di:waypoint x="320" y="352" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="325" y="263" width="30" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNEdge>
                  <bpmndi:BPMNEdge id="Edge_MessageFlow_Reply" bpmnElement="MessageFlow_Reply">
                    <di:waypoint x="540" y="330" />
                    <di:waypoint x="540" y="178" />
                    <bpmndi:BPMNLabel>
                      <dc:Bounds x="546" y="254" width="52" height="14" />
                    </bpmndi:BPMNLabel>
                  </bpmndi:BPMNEdge>
                </bpmndi:BPMNPlane>
              </bpmndi:BPMNDiagram>
            </bpmn:definitions>
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "whiteboard-blank",
            name: "Whiteboard Canvas",
            kind: .whiteboard,
            code: WhiteboardSupport.blankWhiteboardXML,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "whiteboard-architecture",
            name: "System Architecture Whiteboard",
            kind: .whiteboard,
            code: WhiteboardSupport.starterArchitectureXML,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "sql-ddl-ecommerce",
            name: "SQL DDL Schema",
            kind: .sqlDDL,
            code: SQLDDLSupport.starterEcommerceSQLDDL,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "dbml-schema",
            name: "DBML Schema",
            kind: .dbml,
            code: SQLDDLSupport.starterEcommerceDBML,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "json-sample",
            name: "JSON Document",
            kind: .jsonData,
            code: JSONDataSupport.starterJSON,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "mermaid-flowchart",
            name: "Mermaid Flowchart",
            kind: .mermaid,
            code: MermaidSupport.blankFlowchart,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "mermaid-sequence",
            name: "Mermaid Sequence",
            kind: .mermaid,
            code: MermaidSupport.sequenceTemplate,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "mermaid-state",
            name: "Mermaid State Diagram",
            kind: .mermaid,
            code: MermaidSupport.stateTemplate,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "mermaid-er",
            name: "Mermaid ER Diagram",
            kind: .mermaid,
            code: MermaidSupport.erTemplate,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "likec4-architecture",
            name: "LikeC4 C4 Architecture",
            kind: .likeC4,
            code: LikeC4Support.blankModel,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "likec4-landscape",
            name: "LikeC4 Landscape (As-Is / To-Be)",
            kind: .likeC4,
            code: LikeC4Support.systemLandscapeTemplate,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "http-requests",
            name: "HTTP Requests (.http)",
            kind: .httpRequest,
            code: JSONDataSupport.starterHTTPRequests,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "markdown-doc",
            name: "Markdown Document",
            kind: .markdown,
            code: """
            # Architecture Decision Record

            ## Context

            Describe the background, constraints, and forces driving this change.

            ## Decision

            - Primary approach and key trade-offs
            - Open follow-up items

            | Component | Owner | Status |
            | --- | --- | --- |
            | API Gateway | Platform | Proposed |
            | Worker | Core | Ready |

            ```plantuml
            @startuml
            Client -> Gateway : HTTPS Request
            Gateway -> Worker : Enqueue Job
            @enduml
            ```
            """,
            isBuiltIn: true
        ),
        DiagramTemplate(
            id: "walkthrough-board",
            name: "Walkthrough Board",
            kind: .markdown,
            code: """
            ---
            type: walkthrough
            title: Feature Architecture Walkthrough
            ---

            # Feature Architecture Walkthrough

            > Branch-scoped RFC combining architecture diagrams, live `code_peek` snippets, evidence, and linked lenses.

            ## 1. Flow Overview

            ```plantuml
            @startuml
            !pragma layout smetana
            Client -> Gateway : Request
            Gateway -> Service : Handle
            Service --> Client : Response
            @enduml
            ```

            ## 2. Key Code Changes

            ```code_peek
            path: README.md
            lines: 1-10
            caption: Anchor a file in this workspace or a configured linkedRepo
            ```

            ## 3. Evidence

            ```evidence
            kind: log
            title: Verification Notes
            caption: Attach screenshots or outputs with `topograph attach`
            content: Validation passed locally.
            ```

            ## 4. Go Deeper

            ```go_deeper
            [{"title": "Open Module README", "description": "Baseline architecture reference", "path": "README.md"}]
            ```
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
        let candidateURL: URL
        if FileManager.default.fileExists(atPath: storageURL.path) {
            candidateURL = storageURL
        } else if let legacyStorageURL, FileManager.default.fileExists(atPath: legacyStorageURL.path) {
            candidateURL = legacyStorageURL
        } else {
            return PersistedCatalog()
        }
        guard let data = try? Data(contentsOf: candidateURL),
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
