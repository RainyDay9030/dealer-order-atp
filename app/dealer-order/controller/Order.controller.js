// 화면의 버튼을 눌렀을 때 하는 일. step3.http에서 손으로 보내던 요청을 코드가 대신 보낸다.
sap.ui.define([
  "sap/ui/core/mvc/Controller",
  "sap/ui/model/json/JSONModel",
  "sap/m/MessageBox",
  "sap/m/MessageToast"
], (Controller, JSONModel, MessageBox, MessageToast) => {
  "use strict"

  const BASE = "/odata/v4/dealer"   // 2단계에서 만든 대리점 창구 주소

  return Controller.extend("dealer.order.controller.Order", {

    // 화면이 처음 열릴 때 한 번 실행
    onInit() {
      this.model = new JSONModel({
        user: "gangnam", account: {}, materials: [], materialId: "", qty: 1,
        cart: [], poNo: "", deliveryDate: "", result: null
      })
      this.getView().setModel(this.model)
      this.loadMasterData()
    },

    // 서버 호출 공통 함수 = .http 파일의 요청 한 개
    async call(method, path, body) {
      const user = this.model.getProperty("/user")
      const res = await fetch(BASE + path, {
        method,
        headers: {
          "Authorization": "Basic " + btoa(user + ":1234"),   // Authorization: Basic gangnam:1234
          "Content-Type": "application/json"
        },
        body: body ? JSON.stringify(body) : undefined
      })
      const data = res.status === 204 ? null : await res.json()
      if (!res.ok) throw new Error(data?.error?.message || res.statusText)
      return data
    },

    // 내 정보(잔여 여신)와 자재 목록 불러오기 = GET MyAccount, GET Materials
    async loadMasterData() {
      try {
        const [account, materials] = await Promise.all([
          this.call("GET", "/MyAccount"),
          this.call("GET", "/Materials?$orderby=materialNo")
        ])
        this.model.setProperty("/account", account.value[0] || {})
        this.model.setProperty("/materials", materials.value)
        this.model.setProperty("/materialId", materials.value[0]?.ID || "")
        this.model.setProperty("/cart", [])
        this.model.setProperty("/result", null)
      } catch (e) {
        MessageBox.error("데이터를 불러오지 못했습니다: " + e.message)
      }
    },

    // 대리점 계정을 바꾸면 그 대리점 정보로 다시 불러온다
    onUserChange() {
      this.loadMasterData()
    },

    // [담기] 선택한 자재와 수량을 장바구니에 넣는다
    onAddItem() {
      const id = this.model.getProperty("/materialId")
      const qty = Number(this.model.getProperty("/qty"))
      const m = this.model.getProperty("/materials").find((x) => x.ID === id)
      if (!m || !qty) return MessageToast.show("자재와 수량을 확인하세요")

      const cart = this.model.getProperty("/cart")
      cart.push({ material_ID: id, materialNo: m.materialNo, description: m.description,
                  requestedQty: qty, confirmedQty: null, atpStatus: null })
      this.model.setProperty("/cart", cart)
      this.model.setProperty("/result", null)
    },

    // [X] 장바구니에서 한 줄 지우기
    onRemoveItem(event) {
      const index = Number(event.getSource().getBindingContext().getPath().split("/").pop())
      const cart = this.model.getProperty("/cart")
      cart.splice(index, 1)
      this.model.setProperty("/cart", cart)
    },

    // [가용성 확인] = POST checkAvailability (step3.http 3-2)
    async onCheckAtp() {
      const cart = this.model.getProperty("/cart")
      if (!cart.length) return MessageToast.show("품목을 먼저 담으세요")
      try {
        const res = await this.call("POST", "/checkAvailability", {
          items: cart.map((i) => ({ material_ID: i.material_ID, requestedQty: i.requestedQty }))
        })
        res.value.forEach((r, idx) => {
          cart[idx].confirmedQty = r.confirmedQty
          cart[idx].atpStatus = r.atpStatus
        })
        this.model.setProperty("/cart", cart)
      } catch (e) {
        MessageBox.error(e.message)
      }
    },

    // [주문 제출] = POST Orders (3-3) → POST Orders(ID)/submit (3-4)
    async onSubmit() {
      const cart = this.model.getProperty("/cart")
      if (!cart.length) return MessageToast.show("품목을 먼저 담으세요")
      try {
        const order = await this.call("POST", "/Orders", {
          customerPoNo: this.model.getProperty("/poNo") || undefined,
          requestedDeliveryDate: this.model.getProperty("/deliveryDate") || undefined,
          items: cart.map((i) => ({ material_ID: i.material_ID, requestedQty: i.requestedQty }))
        })
        const done = await this.call("POST", `/Orders(${order.ID})/submit`, {})

        const result = done.status === "CONFIRMED"
          ? { type: "Success", text: `주문 ${done.orderNo} 확정 · SAP 판매오더 ${done.sapSalesOrderNo}` }
          : { type: "Warning", text: `주문 ${done.orderNo} 여신 보류 · 영업 담당자 승인 대기 (${done.sapMessage})` }
        await this.loadMasterData()            // 잔여 여신·장바구니 새로고침
        this.model.setProperty("/result", result)
      } catch (e) {
        this.model.setProperty("/result", { type: "Error", text: e.message })
      }
    },

    // ── 화면 표시용 변환 함수 ──────────────────────────────
    formatWon(v) {
      return v == null ? "" : Number(v).toLocaleString("ko-KR") + "원"
    },
    formatAtpText(confirmed, status) {
      if (!status) return "확인 전"
      const label = { FULL: "전량 확정", PARTIAL: "부분 확정", NONE: "재고 없음" }[status]
      return `${Number(confirmed)}개 · ${label}`
    },
    formatAtpState(status) {
      return { FULL: "Success", PARTIAL: "Warning", NONE: "Error" }[status] || "None"
    }
  })
})