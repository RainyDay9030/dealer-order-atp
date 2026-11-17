// 시작 파일: 화면(Order.view.xml)을 불러와 index.html의 content 자리에 붙인다
sap.ui.define(["sap/ui/core/mvc/XMLView"], (XMLView) => {
  "use strict"
  XMLView.create({ viewName: "dealer.order.view.Order" }).then((view) => view.placeAt("content"))
})