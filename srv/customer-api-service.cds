// ============================================================================
//  srv/customer-api-service.cds — 외부 시스템용 고객(거래처) API
//  거래처 등록 승인 앱(customer-onboarding)이 최종 승인 때 이 API로 고객을 만듭니다.
//  SAP 비유: S/4HANA 표준 API "API_BUSINESS_PARTNER" + 통신 사용자(Communication User)
//  주소: http://localhost:4004/odata/v4/customer-api
// ============================================================================
using { com.dealer.b2b as db } from '../db/schema';

@requires: 'CustomerIntegration'   // 사람 사용자가 아니라 "연동 전용 기술 사용자"만 호출
@path    : '/odata/v4/customer-api'
service CustomerApiService {

    // 조회(중복 확인)와 생성만 허용 — 수정·삭제는 이 API로 할 수 없음
    @restrict: [{ grant: ['READ', 'CREATE'] }]
    entity Customers as projection on db.Customers {
        ID, customerNo, name, bizRegNo,
        salesOrg, distributionChannel, division,
        creditLimit, currency, isBlocked,
        createdAt, createdBy
    };
}

// 고객번호는 이 시스템이 채번합니다(SAP의 번호 범위처럼). 호출하는 쪽은 보낼 수 없음.
annotate CustomerApiService.Customers with {
    customerNo @readonly;
};