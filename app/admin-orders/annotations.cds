using AdminService as service from '../../srv/admin-service';

// ── 주문 목록·상세 화면 ─────────────────────────────────────────
annotate service.Orders with @(
    // 상세 화면 맨 위 제목
    UI.HeaderInfo      : {
        TypeName      : '주문',
        TypeNamePlural: '주문 목록',
        Title         : { Value: orderNo },
        Description   : { Value: customer.name }
    },

    // 목록 위 검색 조건
    UI.SelectionFields : [ status, requestedDeliveryDate ],

    // 목록 화면의 열 + 버튼
    UI.LineItem        : [
        { Value: orderNo,         Label: '접수번호' },
        { Value: customer.name,   Label: '대리점' },
        { Value: totalAmount,     Label: '주문금액' },
        { Value: status,          Label: '상태', Criticality: statusCriticality },
        { Value: sapSalesOrderNo, Label: 'SAP 오더번호' },
        { $Type: 'UI.DataFieldForAction', Action: 'AdminService.approveCredit', Label: '여신 승인' },
        { $Type: 'UI.DataFieldForAction', Action: 'AdminService.rejectOrder',   Label: '반려' }
    ],

    // 상세 화면의 "기본 정보" 칸 묶음
    UI.FieldGroup #GeneratedGroup : {
        $Type : 'UI.FieldGroupType',
        Data  : [
            { Value: orderNo,               Label: '접수번호' },
            { Value: customerPoNo,          Label: '대리점 발주번호' },
            { Value: orderType,             Label: '오더유형' },
            { Value: requestedDeliveryDate, Label: '납품요청일' },
            { Value: status,                Label: '상태', Criticality: statusCriticality },
            { Value: totalAmount,           Label: '주문금액' },
            { Value: sapSalesOrderNo,       Label: 'SAP 오더번호' },
            { Value: sapMessage,            Label: '처리 메시지' }
        ]
    },

    // 상세 화면의 구역: 기본 정보 + 품목
    UI.Facets          : [
        { $Type: 'UI.ReferenceFacet', ID: 'GeneratedFacet1', Label: '기본 정보', Target: '@UI.FieldGroup#GeneratedGroup' },
        { $Type: 'UI.ReferenceFacet', ID: 'ItemsFacet',      Label: '품목',     Target: 'items/@UI.LineItem' }
    ]
);

// ── 상세 화면의 품목 표 ─────────────────────────────────────────
annotate service.OrderItems with @(
    UI.LineItem: [
        { Value: itemNo,                Label: '품목' },
        { Value: material.materialNo,   Label: '자재' },
        { Value: requestedQty,          Label: '요청수량' },
        { Value: confirmedQty,          Label: '확정수량' },
        { Value: openQty,               Label: '미확정' },
        { Value: atpStatus,             Label: 'ATP' },
        { Value: confirmedDeliveryDate, Label: '확정납기' }
    ]
);

// ── (생성기가 만든 부분) 고객 선택 도움말 ────────────────────────
annotate service.Orders with {
    customer @Common.ValueList : {
        $Type : 'Common.ValueListType',
        CollectionPath : 'Customers',
        Parameters : [
            { $Type : 'Common.ValueListParameterInOut',       LocalDataProperty : customer_ID, ValueListProperty : 'ID' },
            { $Type : 'Common.ValueListParameterDisplayOnly', ValueListProperty : 'customerNo' },
            { $Type : 'Common.ValueListParameterDisplayOnly', ValueListProperty : 'name' },
            { $Type : 'Common.ValueListParameterDisplayOnly', ValueListProperty : 'salesOrg' },
            { $Type : 'Common.ValueListParameterDisplayOnly', ValueListProperty : 'distributionChannel' }
        ]
    }
};