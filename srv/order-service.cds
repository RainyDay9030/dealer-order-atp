using { com.dealer.b2b as db } from '../db/schema';

@requires: 'Dealer'
@path    : '/odata/v4/dealer'
service DealerOrderService {

    // 대리점 본인 정보 (여신 사용액은 숨기고 잔여 여신만 노출)
    @readonly
    @restrict: [{ grant: 'READ', where: 'customerNo = $user.customerNo' }]
    entity MyAccount  as projection on db.Customers excluding { creditExposure, createdBy, modifiedBy };

    // 자재 카탈로그 (실재고는 숨김 → ATP 액션으로만 확인)
    @readonly
    entity Materials  as projection on db.Materials excluding { availableQty, createdBy, modifiedBy };

    // 내 주문만 조회·생성·제출 (바운드 액션도 grant에 넣어야 호출 가능)
    @restrict: [{ grant: ['READ', 'CREATE', 'submit'], where: 'customer.customerNo = $user.customerNo' }]
    entity Orders     as projection on db.Orders actions {
        action submit() returns Orders;
    };

    entity OrderItems as projection on db.OrderItems;   // Orders 딥 인서트로만 생성

    type AtpRequest { material_ID : UUID; requestedQty : db.Quantity; }
    type AtpResult  { material_ID : UUID; materialNo : String(40);
                      requestedQty : db.Quantity; confirmedQty : db.Quantity; atpStatus : db.AtpStatus; }

    // 실시간 ATP 조회 — 저장하지 않고 결과만 반환
    action checkAvailability(items : many AtpRequest) returns many AtpResult;
}

// 서버가 채번·계산하는 필드는 클라이언트 입력 차단
// (@mandatory인 customer도 @readonly가 우선 → 핸들러에서 채울 수 있음)
annotate DealerOrderService.Orders with {
    orderNo @readonly; customer @readonly; status @readonly; totalAmount @readonly;
    currency @readonly; sapSalesOrderNo @readonly; sapMessage @readonly;
};
annotate DealerOrderService.OrderItems with {
    itemNo @readonly; confirmedQty @readonly; confirmedDeliveryDate @readonly; atpStatus @readonly;
    uom @readonly; netPrice @readonly; netAmount @readonly; currency @readonly;
};