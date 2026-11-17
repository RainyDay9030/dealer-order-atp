using { com.dealer.b2b as db } from '../db/schema';

@requires: 'SalesAdmin'
@path    : '/odata/v4/admin'
service AdminService {
    @odata.draft.enabled entity Customers as projection on db.Customers;
    @odata.draft.enabled entity Materials as projection on db.Materials;

    @readonly
    entity Orders as projection on db.Orders {
        *,
        // Fiori 색상: 3=초록, 2=주황, 1=빨강, 0=회색
        case status when 'CONFIRMED' then 3 when 'CREDIT_BLOCK' then 2 when 'REJECTED' then 1 else 0 end as statusCriticality : Integer
    } actions {
        action approveCredit()              returns Orders;
        action rejectOrder(reason : String) returns Orders;
    };
    @readonly entity OrderItems as projection on db.OrderItems;
}