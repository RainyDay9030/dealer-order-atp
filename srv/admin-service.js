import cds from '@sap/cds'
import { confirmOrder, readOrder } from './lib/sales-order.js'

export default class AdminService extends cds.ApplicationService {
  init() {
    const { Orders } = this.entities
    const db = cds.entities('com.dealer.b2b')

    // 여신 보류 승인 → SAP 오더 생성 (SAP의 VKM1 여신 해제와 같은 역할)
    this.on('approveCredit', Orders, async req => {
      const [{ ID }] = req.params
      const order = await readOrder(ID)
      if (order.status !== 'CREDIT_BLOCK') return req.reject(409, '여신 보류 상태의 주문만 승인할 수 있습니다.')
      await confirmOrder(order)
      return SELECT.one.from(Orders, ID)
    })

    // 반려
    this.on('rejectOrder', Orders, async req => {
      const [{ ID }] = req.params
      const order = await SELECT.one.from(db.Orders, ID)
      if (!['SUBMITTED', 'CREDIT_BLOCK'].includes(order.status)) return req.reject(409, `반려할 수 없는 상태입니다: ${order.status}`)
      await UPDATE(db.Orders, ID).set({ status: 'REJECTED', sapMessage: req.data.reason })
      return SELECT.one.from(Orders, ID)
    })

    return super.init()
  }
}