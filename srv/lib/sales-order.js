import cds from '@sap/cds'

// db 엔티티는 함수 안에서 꺼낸다
const db = () => cds.entities('com.dealer.b2b')

/** ATP 체크 — 자재별 가용재고에서 요청수량을 품목 순서대로 차감 */
export async function checkAtp(items) {
  const { Materials } = db()
  const ids = [...new Set(items.map(i => i.material_ID))]
  const mats = await SELECT.from(Materials).columns('ID', 'materialNo', 'availableQty').where({ ID: { in: ids } })
  const stock = Object.fromEntries(mats.map(m => [m.ID, Number(m.availableQty)]))

  return items.map(i => {
    const mat = mats.find(m => m.ID === i.material_ID)
    if (!mat) throw cds.error(400, `자재를 찾을 수 없습니다: ${i.material_ID}`)
    const requested = Number(i.requestedQty)
    const confirmed = Math.min(requested, stock[i.material_ID])
    stock[i.material_ID] -= confirmed
    return {
      ID: i.ID, material_ID: i.material_ID, materialNo: mat.materialNo,
      requestedQty: requested, confirmedQty: confirmed,
      atpStatus: confirmed === requested ? 'FULL' : confirmed > 0 ? 'PARTIAL' : 'NONE'
    }
  })
}

/** 여신 체크 — 여신 사용액 + 이번 주문금액 ≤ 여신한도 */
export function passesCreditCheck(customer, orderAmount) {
  return Number(customer.creditExposure) + Number(orderAmount) <= Number(customer.creditLimit)
}

/** SAP 판매오더 생성 (Mock) */
export async function createSapSalesOrder(order) {
  const { Orders } = db()
  const { max } = await SELECT.one.from(Orders).columns('max(sapSalesOrderNo) as max')
  const next = String(Number(max ?? '12344') + 1).padStart(10, '0')
  return { salesOrder: next, message: `Standard Order ${Number(next)} has been saved` }
}

/** 오더 확정 — 재고 차감 → SAP 오더 생성 → 여신 사용액 증가 → CONFIRMED */
export async function confirmOrder(order) {
  const { Customers, Materials, Orders } = db()
  for (const it of order.items) {
    if (Number(it.confirmedQty) <= 0) continue
    const n = await UPDATE(Materials, it.material_ID)
      .with({ availableQty: { '-=': it.confirmedQty } })
      .where({ availableQty: { '>=': it.confirmedQty } })
    if (!n) throw cds.error(409, `품목 ${it.itemNo}: 재고가 변경되었습니다. 가용성을 다시 확인하세요.`)
  }
  const sap = await createSapSalesOrder(order)
  await UPDATE(Customers, order.customer_ID).with({ creditExposure: { '+=': order.totalAmount } })
  await UPDATE(Orders, order.ID).set({ status: 'CONFIRMED', sapSalesOrderNo: sap.salesOrder, sapMessage: sap.message })
}

/** 주문 + 품목 + 고객을 한 번에 읽기 */
export function readOrder(ID) {
  const { Orders } = db()
  return SELECT.one.from(Orders, ID).columns(o => { o`.*`, o.items(i => i`.*`), o.customer(c => c`.*`) })
}