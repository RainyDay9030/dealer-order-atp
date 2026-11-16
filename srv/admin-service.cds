using { com.dealer.b2b as db } from '../db/schema';

@requires: 'SalesAdmin'
@path    : '/odata/v4/admin'
service AdminService {
    @odata.draft.enabled entity Customers as projection on db.Customers;
    @odata.draft.enabled entity Materials as projection on db.Materials;

    @readonly
    entity Orders as projection on db.Orders actions {
        action approveCredit()              returns Orders;   // 여신 보류 승인 → SAP 오더 생성
        action rejectOrder(reason : String) returns Orders;   // 반려 (이름을 reject로 하면 기본 메서드와 충돌)
    };
    @readonly entity OrderItems as projection on db.OrderItems;
}