/* ============================================================================
 *  대리점용 B2B 모바일 주문 접수 & 실시간 가용성(ATP) 확인 시스템
 *  Layer   : Persistence (db)
 *  File    : db/schema.cds
 *
 *  설계 원칙
 *   - 기술 키(ID)는 UUID(cuid), 비즈니스 키(고객번호·자재번호·오더번호)는 별도 필드 + @assert.unique
 *   - 생성/수정 이력은 managed aspect (createdAt, createdBy, modifiedAt, modifiedBy)
 *   - 필드 주석의 [ ] 안은 대응되는 SAP SD 테이블-필드 (S/4HANA 연동 시 매핑 기준)
 *   - 금액 Decimal(15,2) / 수량 Decimal(13,3) — SAP CURR/QUAN 도메인과 동일 자릿수
 * ========================================================================== */
namespace com.dealer.b2b;

using {
    cuid,
    managed,
    Currency
} from '@sap/cds/common';


// ─────────────────────────────────────────────────────────────────────────────
//  1. 재사용 도메인 타입 (Domain Types)
// ─────────────────────────────────────────────────────────────────────────────

/** 금액 — SAP CURR(15,2) */
type Amount        : Decimal(15, 2);

/** 수량 — SAP QUAN(13,3) */
type Quantity      : Decimal(13, 3);

/** 수량 단위 — SAP MEINS/VRKME (EA, BOX, KG ...) */
type UnitOfMeasure : String(3);

/** 주문 헤더 처리 상태 — 포털 오더의 라이프사이클 */
type OrderStatus   : String(15) enum {
    Draft         = 'DRAFT';        // 대리점 작성 중 (임시저장)
    Submitted     = 'SUBMITTED';    // 주문 제출 → ATP·여신 체크 대기
    CreditBlocked = 'CREDIT_BLOCK'; // 여신 초과로 보류 [VBAK-CMGST, ECC는 VBUK — 신용관리 담당자 승인 필요]
    Confirmed     = 'CONFIRMED';    // ATP 확정 + SAP 판매오더 생성 완료
    Rejected      = 'REJECTED';     // 영업 담당자 반려 / SAP 생성 실패
    Cancelled     = 'CANCELLED';    // 대리점 취소
};

/** 품목 ATP 확정 상태 — 요청수량 대비 확정수량 결과 */
type AtpStatus     : String(10) enum {
    Full    = 'FULL';    // 전량 확정 (confirmedQty = requestedQty)
    Partial = 'PARTIAL'; // 부분 확정 (0 < confirmedQty < requestedQty)
    None    = 'NONE';    // 확정 불가 (가용재고 없음)
};


// ─────────────────────────────────────────────────────────────────────────────
//  2. 마스터 데이터 (Master Data)
// ─────────────────────────────────────────────────────────────────────────────

/**
 * 고객(대리점) 마스터 — SAP 고객 / Business Partner(고객 역할) + 판매영역 데이터
 * 1개 대리점 = 1개 판매영역(VKORG/VTWEG/SPART)으로 단순화
 */
@assert.unique: { customerNo: [customerNo] }
entity Customers : cuid, managed {
    customerNo          : String(10) @mandatory;   // 고객번호        [KNA1-KUNNR / BP 번호]
    name                : String(80) @mandatory;   // 대리점명        [KNA1-NAME1]
    bizRegNo            : String(10);              // 사업자등록번호  [KNA1-STCD2 / BP 세금번호] ← 거래처 등록 앱 연동 때 추가
    salesOrg            : String(4);               // 영업조직        [KNVV-VKORG]
    distributionChannel : String(2);               // 유통경로        [KNVV-VTWEG]
    division            : String(2);               // 제품군          [KNVV-SPART]

    // ── 여신관리 (Credit Management) ──────────────────────────────────────
    // 주문 제출 시 "여신 사용액 + 이번 주문 금액 > 여신한도" 이면 CREDIT_BLOCK 처리 (3단계 로직)
    @Measures.ISOCurrency: currency_code
    @assert.range        : [0, _]
    creditLimit         : Amount default 0;        // ★ 여신한도      [UKMBP_CMS_SGM-CREDIT_LIMIT / 구 KNKK-KLIMK]

    @Measures.ISOCurrency: currency_code
    creditExposure      : Amount default 0;        // 여신 사용액     [미결 오더 + 미결 출하 + 미수금 합계]

    @Measures.ISOCurrency: currency_code
    availableCredit     : Amount = creditLimit - creditExposure; // 잔여 여신 (계산 필드, 조회 시 산출)

    currency            : Currency;                // 여신 통화       [WAERS]  → currency_code (FK)
    isBlocked           : Boolean default false;   // 판매 블록 여부  [KNVV-AUFSD]

    orders              : Association to many Orders
                              on orders.customer = $self;
}


/**
 * 자재(제품) 마스터 — SAP Material / Product
 * ATP는 원래 자재 + 플랜트 단위로 계산되나, 포트폴리오 범위에서는 자재당 출하 플랜트 1개로 단순화
 */
@assert.unique: { materialNo: [materialNo] }
entity Materials : cuid, managed {
    materialNo    : String(40) @mandatory;         // 자재번호        [MARA-MATNR, S/4는 40자리]
    description   : String(40);                    // 자재내역        [MAKT-MAKTX]
    materialGroup : String(9);                     // 자재그룹        [MARA-MATKL]
    baseUnit      : UnitOfMeasure;                 // 기본단위        [MARA-MEINS]
    plant         : String(4);                     // 출하 플랜트     [MARC-WERKS]

    @Measures.ISOCurrency: currency_code
    unitPrice     : Amount;                        // 대리점 공급 단가 [가격조건 PR00, 단순화]
    currency      : Currency;

    // 3단계에서 ATP 체크의 Mock 재고로 사용 → 이후 S/4HANA ATP API 호출로 대체 가능
    @Measures.Unit: baseUnit
    availableQty  : Quantity default 0;            // 가용 재고수량   [ATP 가용수량, MD04/CO09 참고]
}


// ─────────────────────────────────────────────────────────────────────────────
//  3. 트랜잭션 데이터 (Transactional Data) — 판매오더 Header / Item
// ─────────────────────────────────────────────────────────────────────────────

/**
 * 주문 헤더 — 대리점이 포털에서 접수한 주문 (SAP 판매오더 VBAK 대응)
 * 포털 접수번호(orderNo)와 SAP 판매오더번호(sapSalesOrderNo)를 분리 관리:
 *   포털 접수 → ATP/여신 체크 → S/4HANA 판매오더 생성 → VBELN 회신 저장
 */
@assert.unique: { orderNo: [orderNo] }
entity Orders : cuid, managed {
    orderNo               : String(12);                       // 포털 접수번호 (예: W2610290001, 3단계에서 채번)
    customer              : Association to Customers
                                @mandatory @assert.target;    // 주문처(Sold-to) [VBAK-KUNNR]
    customerPoNo          : String(35);                       // 대리점 발주번호 [VBAK-BSTKD]
    orderType             : String(4) default 'OR';           // 오더유형        [VBAK-AUART, OR=표준오더]
    requestedDeliveryDate : Date;                             // 납품요청일      [VBAK-VDATU]
    status                : OrderStatus default 'DRAFT';      // 포털 처리 상태

    @Measures.ISOCurrency: currency_code
    totalAmount           : Amount default 0;                 // 오더 순금액     [VBAK-NETWR]
    currency              : Currency;                         // 전표 통화       [VBAK-WAERK]

    // ── S/4HANA 연동 결과 ─────────────────────────────────────────────────
    sapSalesOrderNo       : String(10);                       // ★ SAP 판매오더번호 [VBAK-VBELN] 생성 전 null
    sapMessage            : String(255);                      // SAP 연동 결과/오류 메시지 (BAPIRET2 메시지 대응)

    items                 : Composition of many OrderItems
                                on items.order = $self;       // 헤더 삭제 시 품목도 함께 삭제 (Deep Insert/Delete)
}


/**
 * 주문 품목 — 판매오더 Item + Schedule Line 결과 (VBAP / VBEP 대응)
 * SAP은 품목(VBAP)에 요청수량, 일정라인(VBEP)에 확정수량을 두지만
 * 모바일 주문 범위에서는 품목당 확정 일정라인 1개로 단순화하여 한 엔티티에 보관
 */
@assert.unique: { itemNo: [order, itemNo] }
entity OrderItems : cuid, managed {
    order                 : Association to Orders @mandatory; // 소속 헤더 (Composition 역참조)
    itemNo                : Integer;                          // 품목번호        [VBAP-POSNR, 10·20·30 단위 채번]
    material              : Association to Materials
                                @mandatory @assert.target;    // 자재            [VBAP-MATNR]

    @Measures.Unit: uom
    @assert.range : [(0), _]                                  // 0 초과만 허용
    requestedQty          : Quantity @mandatory;              // ★ 요청수량      [VBAP-KWMENG / VBEP-WMENG]

    @Measures.Unit: uom
    confirmedQty          : Quantity default 0;               // ★ 확정수량      [VBEP-BMENG] ATP 체크 결과

    @Measures.Unit: uom
    openQty               : Quantity = requestedQty - confirmedQty; // 미확정 수량 (계산 필드)

    uom                   : UnitOfMeasure;                    // 판매단위        [VBAP-VRKME]
    confirmedDeliveryDate : Date;                             // 확정 납기일     [VBEP-EDATU]
    atpStatus             : AtpStatus;                        // ATP 확정 상태 (FULL/PARTIAL/NONE)

    @Measures.ISOCurrency: currency_code
    netPrice              : Amount;                           // 단가            [VBAP-NETPR]

    @Measures.ISOCurrency: currency_code
    netAmount             : Amount;                           // 품목 순금액     [VBAP-NETWR] = 단가 × 요청수량
    currency              : Currency;                         // 통화            [VBAP-WAERK]
}
