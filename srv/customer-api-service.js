// ============================================================================
//  srv/customer-api-service.js — CustomerApiService의 로직
//  SAP 비유: BP 생성 시 번호 범위로 고객번호(KUNNR)를 매기고, 세금번호 중복을 막는 것
// ============================================================================
import cds from '@sap/cds'

export default class CustomerApiService extends cds.ApplicationService {
  init () {
    const { Customers } = this.entities
    const db = cds.entities('com.dealer.b2b')

    this.before('CREATE', Customers, async req => {
      const d = req.data

      // 같은 사업자등록번호의 고객이 이미 있으면 거부 (409)
      if (d.bizRegNo) {
        const dup = await SELECT.one.from(db.Customers).columns('customerNo', 'name').where({ bizRegNo: d.bizRegNo })
        if (dup) return req.reject(409, `이미 등록된 사업자등록번호입니다: ${dup.customerNo} ${dup.name}`)
      }

      // 고객번호 채번: 가장 큰 번호 + 100 (1000400 → 1000500)
      const last = await SELECT.one.from(db.Customers).columns('max(customerNo) as maxNo')
      d.customerNo = String(Number(last?.maxNo ?? 1000000) + 100)
    })

    return super.init()
  }
}