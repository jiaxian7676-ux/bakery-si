export const products = [
  { id: "salt-bread", name: "鹽可頌", price: 55, image: "images/salt-bread.jpg", description: "外層酥香、內裡柔軟，點綴一抹海鹽。" },
  { id: "toast", name: "天然酵母吐司", price: 120, image: "images/toast.jpg", description: "天然酵母慢發酵，麥香柔和、口感細緻。" },
  { id: "cinnamon-rolls", name: "肉桂捲", price: 65, image: "images/cinnamon-rolls.jpg", description: "香甜肉桂與奶油交織，現烤最美味。" },
];

export const formatPrice = (amount) => `NT$${amount.toLocaleString("zh-TW")}`;
