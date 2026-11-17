# 대리점 B2B 모바일 주문 · 실시간 ATP 확인 시스템

대리점이 휴대폰으로 주문을 넣으면 **가용성(ATP) 체크 → 여신 체크 → SAP 판매오더 생성**까지 이어지는 SAP SD 주문 흐름을 **SAP BTP(CAP, Node.js)** 위에 구현한 포트폴리오 프로젝트입니다.

| 대리점 앱 (모바일) | 관리자 앱 (Fiori Elements) |
| --- | --- |
| ![대리점 앱](docs/images/dealer-app.png) | ![관리자 앱](docs/images/admin-app.png) |

---

## 1. 업무 시나리오

1. 대리점이 모바일 화면에서 자재와 수량을 담고 **가용성 확인**을 누르면 품목별 확정수량이 바로 표시됩니다 (전량 / 부분 / 불가).
2. **주문 제출**을 누르면 서버가 ATP를 확정하고 여신을 체크합니다.
3. 여신 사용액 + 주문금액이 여신한도 이내면 **SAP 판매오더번호를 발번**하고 확정합니다.
4. 한도를 넘으면 **여신 보류(CREDIT_BLOCK)** 상태로 멈추고, 본사 영업 담당자가 관리자 앱에서 승인하거나 반려합니다.

```mermaid
stateDiagram-v2
    [*] --> DRAFT: 주문 생성 (대리점)
    DRAFT --> ATP체크: 주문 제출
    ATP체크 --> 재고없음: 전 품목 확정 불가
    재고없음 --> [*]: 400 오류 · 롤백
    ATP체크 --> 여신체크: 1개 이상 확정
    여신체크 --> CONFIRMED: 한도 이내 · SAP 오더번호 발번
    여신체크 --> CREDIT_BLOCK: 한도 초과
    CREDIT_BLOCK --> CONFIRMED: 관리자 여신 승인
    CREDIT_BLOCK --> REJECTED: 관리자 반려
```

## 2. 아키텍처

```mermaid
flowchart TB
    subgraph UI["화면 (app/)"]
        D["대리점 앱<br/>SAPUI5 freestyle · 모바일"]
        A["관리자 앱<br/>Fiori Elements List Report"]
    end
    subgraph CAP["CAP 서버 (Node.js)"]
        S1["DealerOrderService<br/>/odata/v4/dealer"]
        S2["AdminService<br/>/odata/v4/admin"]
        H["핸들러 · 공통 로직<br/>채번 · ATP · 여신 · 오더 확정"]
    end
    DB[("DB<br/>로컬 SQLite → HANA Cloud")]
    S4["S/4HANA<br/>판매오더 · ATP API (확장 예정)"]

    D -- "OData V4 (HTTP + JSON)" --> S1
    A -- "OData V4" --> S2
    S1 --> H
    S2 --> H
    H -- "CQL" --> DB
    H -. "Mock → API 교체" .-> S4
```

| 층 | 폴더 | 내용 |
| --- | --- | --- |
| 도메인 모델 | `db/` | 고객, 자재, 주문 헤더, 주문 품목 (CDS) + 샘플 데이터 (CSV) |
| 서비스 | `srv/*.cds` | 역할별 OData 서비스 2개, 권한, 액션 정의 |
| 업무 로직 | `srv/*.js`, `srv/lib/` | 주문 채번, ATP 계산, 여신 체크, 오더 확정, 승인·반려 |
| 화면 | `app/` | 대리점 모바일 주문 앱, 관리자 Fiori 앱 |
| 테스트 | `test/*.http` | REST Client로 실행하는 API 테스트 |

## 3. SAP SD 필드 매핑

CDS 필드마다 대응하는 SAP 테이블-필드를 주석으로 달았습니다 (`db/schema.cds`).

| CDS 엔티티.필드 | SAP 테이블-필드 | 의미 |
| --- | --- | --- |
| `Customers.customerNo` | KNA1-KUNNR | 고객번호 |
| `Customers.creditLimit` | UKMBP_CMS_SGM-CREDIT_LIMIT (ECC: KNKK-KLIMK) | 여신한도 |
| `Customers.isBlocked` | KNVV-AUFSD | 판매 블록 |
| `Materials.materialNo` | MARA-MATNR | 자재번호 |
| `Orders.orderType` | VBAK-AUART | 오더유형 (OR) |
| `Orders.customerPoNo` | VBAK-BSTKD | 고객 발주번호 |
| `Orders.sapSalesOrderNo` | VBAK-VBELN | SAP 판매오더번호 |
| `Orders.status = CREDIT_BLOCK` | VBAK-CMGST (ECC: VBUK) | 여신 보류 상태 |
| `OrderItems.itemNo` | VBAP-POSNR | 품목번호 (10, 20, 30 …) |
| `OrderItems.requestedQty` | VBAP-KWMENG | 요청수량 |
| `OrderItems.confirmedQty` | VBEP-BMENG | ATP 확정수량 |
| `OrderItems.confirmedDeliveryDate` | VBEP-EDATU | 확정 납기일 |

## 4. 주요 기능과 설계 포인트

- **역할별 서비스 분리**: 대리점용과 관리자용 OData 서비스를 나눴습니다. 대리점에는 실재고 수량과 여신 사용액을 노출하지 않습니다.
- **행 단위 권한**: `@restrict ... where customer.customerNo = $user.customerNo`로 대리점은 본인 주문만 조회·생성·제출할 수 있습니다.
- **서버가 정하는 값**: 주문처, 단가, 금액, 품목번호, 접수번호는 클라이언트가 보내도 무시하고(`@readonly`) 서버가 계산합니다.
- **ATP**: 확정수량 = min(요청수량, 가용재고). 같은 자재가 여러 품목에 있으면 앞 품목부터 재고를 할당합니다.
- **여신 체크**: 여신 사용액 + 주문 전체 금액 ≤ 여신한도. SAP 여신관리처럼 미결 오더 금액을 사용액에 포함합니다.
- **동시 주문 대비**: 재고 차감은 "재고 ≥ 차감량"일 때만 성공하는 조건부 UPDATE로 처리하고, 실패하면 409를 반환합니다.
- **트랜잭션 롤백**: 전 품목 재고 없음으로 제출이 거부되면 그 요청에서 저장한 ATP 결과까지 모두 취소됩니다.
- **공통 로직 재사용**: 대리점 제출과 관리자 승인이 같은 오더 확정 함수(`srv/lib/sales-order.js`)를 사용합니다.

## 5. 테스트 시나리오와 결과

샘플 데이터 기준으로 실행해 확인한 결과입니다. `test/step3.http`, `test/dealer.http`로 재현할 수 있습니다.

| # | 시나리오 | 계정 | 입력 | 결과 |
| --- | --- | --- | --- | --- |
| 1 | 정상 확정 | 강남 | 핸드크림 30 + 바디워시 50 (3,240,000원) | CONFIRMED, SAP 오더 0000012346 |
| 2 | 부분 확정 | 강남 | 토너 150 (재고 120) | 확정 120 / 미확정 30, PARTIAL |
| 3 | 재고 없음 | 강남 | 선크림 10 (재고 0) | 400 오류, 품목 ATP 결과 롤백 |
| 4 | 여신 보류 → 승인 | 부산 → 관리자 | 바디워시 20 (720,000원, 잔여 여신 500,000원) | CREDIT_BLOCK → 승인 후 CONFIRMED |
| 5 | 여신 보류 → 반려 | 부산 → 관리자 | 핸드크림 20 | CREDIT_BLOCK → REJECTED |
| 6 | 판매 블록 | 대전 | 아무 자재 | 400 "판매 블록된 대리점입니다" |
| 7 | 권한 분리 | 부산, 강남 | 타 대리점 주문 조회 / 대리점의 관리자 서비스 호출 | 404 / 403 |

## 6. 단순화한 부분과 실제 연동 방법

| 항목 | 이 프로젝트 | 실제 운영 시 |
| --- | --- | --- |
| SAP 판매오더 생성 | 오더번호를 흉내 내는 Mock 함수 | S/4HANA Sales Order API(`API_SALES_ORDER_SRV`) 호출. `createSapSalesOrder` 함수만 교체 |
| 가용성(ATP) | 자재 마스터의 가용수량 | S/4HANA ATP API(`API_AVAIL_TO_PROMISE_CHECK` 등) 호출 |
| 일정라인 | 품목당 1개 (VBAP와 VBEP를 한 엔티티로) | 품목별 복수 일정라인, 리드타임 기반 납기 계산 |
| 플랜트 | 자재당 출하 플랜트 1개 | 자재 + 플랜트 단위 ATP |
| 가격 | 자재 마스터 단가 | 가격결정(조건 기법) |
| 로그인 | 로컬 테스트 계정 (`package.json`) | BTP XSUAA, 대리점 사용자에 고객번호 속성 부여 |
| DB | SQLite (메모리) | SAP HANA Cloud |

## 7. 실행 방법

필요: Node.js 22 이상, `@sap/cds-dk`

```bash
npm i -g @sap/cds-dk
npm i
cds watch
```

| 화면 | 주소 | 로그인 |
| --- | --- | --- |
| 서비스 목록 | http://localhost:4004 | — |
| 대리점 앱 | http://localhost:4004/dealer-order/index.html | 화면 상단에서 대리점 선택 |
| 관리자 앱 | http://localhost:4004/adminorders/index.html | `admin` / `1234` |

테스트 계정 (로컬 전용)

| 계정 | 역할 | 대리점 | 비고 |
| --- | --- | --- | --- |
| gangnam | Dealer | 서울강남대리점 | 잔여 여신 38,000,000원 |
| busan | Dealer | 부산해운대대리점 | 잔여 여신 500,000원 (여신 보류 시연용) |
| daejeon | Dealer | 대전둔산대리점 | 판매 블록 |
| admin | SalesAdmin | — | 여신 승인·반려 |

## 8. 기술 스택

SAP CAP (Node.js, `@sap/cds` 10) · CDS · OData V4 · SAPUI5 · SAP Fiori Elements · SQLite · REST Client · Git

## 9. 배운 점

- **SD 테이블 구조를 시스템으로 다시 이해했다.** 요청수량(VBAP-KWMENG)과 확정수량(VBEP-BMENG)이 왜 다른 테이블에 있는지, 헤더-품목-일정라인 관계를 CDS로 직접 옮기면서 정리할 수 있었다.
- **권한을 "누구인가"와 "무엇을 할 수 있나"로 나눠 보게 됐다.** 401과 403 오류를 직접 겪으며 인증과 권한의 차이를 이해했고 대리점별 데이터 분리를 행 단위 권한 한 줄로 구현했다. PFCG 롤과 조직값 제한이 시스템에서 어떻게 동작하는지 감을 잡았다.
- **실제 연동을 고려해 구조를 나누는 것의 중요성을 알게 됐다.** S/4HANA 없이 Mock으로 먼저 개발하되 판매오더 생성 함수 하나만 교체하면 실제 API로 바뀌도록 공통 로직을 분리했다.