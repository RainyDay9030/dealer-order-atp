import cds from '@sap/cds'
import { checkAtp, passesCreditCheck, confirmOrder, readOrder } from './lib/sales-order.js'

export default class DealerOrderService extends cds.ApplicationService {
  init() {
    const { Orders } = this.entities                     // 서비스 엔티티 (응답용)
    const db = cds.entities('com.dealer.b2b')            // DB 엔티티 (내부 처리용)

    // ① 주문 생성: 주문처는 로그인 사용자로 고정, 채번·품목번호·금액은 서버가 계산
    this.before('CREATE', Orders, async req => {
      const customer = await SELECT.one.from(db.Customers).where({ customerNo: req.user.attr.customerNo })
      if (!customer) return req.reject(403, '대리점 정보가 등록되지 않았습니다.')
      if (customer.isBlocked) return req.reject(400, '판매 블록된 대리점입니다. 영업 담당자에게 문의하세요.')

      const order = req.data
      const items = order.items ?? []
      if (!items.length) return req.reject(400, '품목을 1개 이상 입력하세요.')

      const mats = await SELECT.from(db.Materials).where({ ID: { in: items.map(i => i.material_ID) } })
      let total = 0
      items.forEach((it, idx) => {
        const m = mats.find(m => m.ID === it.material_ID)
        if (!m) return req.error(400, '존재하지 않는 자재입니다.', `items[${idx}]/material_ID`)
        it.itemNo = (idx + 1) * 10                       // POSNR 10, 20, 30 ...
        it.uom = m.baseUnit
        it.netPrice = m.unitPrice
        it.netAmount = Math.round(m.unitPrice * it.requestedQty)
        it.currency_code = m.currency_code
        it.confirmedQty = 0
        total += it.netAmount
      })

      Object.assign(order, {
        customer_ID: customer.ID, currency_code: customer.currency_code,
        status: 'DRAFT', totalAmount: total, sapSalesOrderNo: null,
        orderNo: await nextOrderNo()
      })
    })

    // ② 실시간 ATP 조회 — DB에 저장하지 않고 결과만 반환
    this.on('checkAvailability', req => checkAtp(req.data.items))

    // ③ 주문 제출 — ATP 확정 → 여신 체크 → (통과) SAP 오더 생성 / (초과) 여신 보류
    this.on('submit', Orders, async req => {
      const [{ ID }] = req.params
      const order = await readOrder(ID)
      if (order.status !== 'DRAFT') return req.reject(409, `제출할 수 없는 상태입니다: ${order.status}`)

      const atp = await checkAtp(order.items)
      for (const r of atp) {
        await UPDATE(db.OrderItems, r.ID).set({
          confirmedQty: r.confirmedQty,
          atpStatus: r.atpStatus,
          confirmedDeliveryDate: r.confirmedQty > 0 ? order.requestedDeliveryDate : null
        })
      }
      // 전 품목 확정 불가 → 오류 반환 (req.reject는 트랜잭션 롤백 → 위 UPDATE도 취소됨)
      if (atp.every(r => r.atpStatus === 'NONE')) return req.reject(400, '모든 품목의 가용재고가 없습니다.')
      order.items.forEach(it => Object.assign(it, atp.find(r => r.ID === it.ID)))

      if (passesCreditCheck(order.customer, order.totalAmount)) {
        await confirmOrder(order)
      } else {
        await UPDATE(db.Orders, ID).set({
          status: 'CREDIT_BLOCK',
          sapMessage: `여신한도 초과 (잔여 ${order.customer.availableCredit}원 / 주문 ${order.totalAmount}원)`
        })
      }
      return SELECT.one.from(Orders, ID)
    })

    return super.init()
  }
}

/** 포털 접수번호 채번: W + YYMMDD + 4자리 일련번호 (예: W2610290001)
 *  toISOString은 UTC 기준 → 한국 시간 0~9시에는 전날 날짜가 붙는다 (운영 시 시간대 보정 또는 DB 시퀀스) */
async function nextOrderNo() {
  const { Orders } = cds.entities('com.dealer.b2b')
  const prefix = 'W' + new Date().toISOString().slice(2, 10).replaceAll('-', '')
  const { max } = await SELECT.one.from(Orders).columns('max(orderNo) as max').where({ orderNo: { like: prefix + '%' } })
  const seq = max ? Number(max.slice(-4)) + 1 : 1
  return prefix + String(seq).padStart(4, '0')
}