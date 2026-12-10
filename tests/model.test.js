// Unit tests for Model.js. Run with: node tests/model.test.js
//
// Model.js is deliberately dependency-free so the parsing rules can be checked
// without a Quickshell/QML runtime.

const assert = require("node:assert/strict")
const Model = require("../Model.js")

let failures = 0
function test(name, fn) {
  try {
    fn()
    console.log(`  ok  ${name}`)
  } catch (error) {
    failures += 1
    console.log(`FAIL  ${name}\n      ${error.message}`)
  }
}

function slot(localDatetime, t, desc, extra) {
  return Object.assign({ local_datetime: localDatetime, t: t, weather_desc: desc }, extra || {})
}

function feed(cuaca, lokasi) {
  return JSON.stringify({
    lokasi: lokasi === undefined ? { desa: "Ngasinan", kecamatan: "Kaliwiro", kotkab: "Wonosobo", provinsi: "Jawa Tengah" } : lokasi,
    data: [{ lokasi: lokasi || { desa: "Ngasinan", kecamatan: "Kaliwiro", kotkab: "Wonosobo", provinsi: "Jawa Tengah" }, cuaca: cuaca }]
  })
}

test("rejects an empty body", () => {
  assert.equal(Model.parseForecast("", "2026-12-10 12:00:00", "id").error, "empty")
})

test("rejects a body over the size cap", () => {
  const body = "x".repeat(Model.MAX_RAW_BYTES + 1)
  assert.equal(Model.parseForecast(body, "", "id").error, "size")
})

test("rejects invalid JSON", () => {
  assert.equal(Model.parseForecast("{not json", "", "id").error, "invalid")
})

test("rejects a payload without data", () => {
  assert.equal(Model.parseForecast('{"data":[]}', "", "id").error, "shape")
  assert.equal(Model.parseForecast('{"foo":1}', "", "id").error, "shape")
})

test("reports nodata when every day bucket is empty", () => {
  const result = Model.parseForecast(feed([[], []]), "", "id")
  assert.equal(result.ok, false)
  assert.equal(result.error, "nodata")
  assert.equal(result.location.desa, "Ngasinan")
})

test("picks the latest slot that is not in the future", () => {
  const slots = [
    slot("2026-12-10 09:00:00", 20, "Cerah"),
    slot("2026-12-10 12:00:00", 24, "Berawan"),
    slot("2026-12-10 15:00:00", 26, "Hujan Ringan")
  ]
  assert.equal(Model.pickSlot(slots, "2026-12-10 13:30:00").t, 24)
})

test("falls back to the first future slot when the feed starts ahead", () => {
  const slots = [
    slot("2026-12-11 00:00:00", 19, "Berawan"),
    slot("2026-12-11 03:00:00", 18, "Berawan")
  ]
  assert.equal(Model.pickSlot(slots, "2026-12-10 21:00:00").t, 19)
})

test("falls back to the last past slot when every slot is behind", () => {
  const slots = [slot("2026-12-09 09:00:00", 20, "Cerah"), slot("2026-12-09 12:00:00", 23, "Cerah")]
  assert.equal(Model.pickSlot(slots, "2026-12-10 21:00:00").t, 23)
})

test("reads humidity from hu when humidity is null", () => {
  assert.equal(Model.humidityOf({ hu: 96, humidity: null }), 96)
  assert.equal(Model.humidityOf({ hu: null, humidity: 81 }), 81)
  assert.equal(Model.humidityOf({ hu: null, humidity: null }), null)
})

test("parses a full feed into current weather and three days", () => {
  const cuaca = [
    [
      slot("2026-12-10 09:00:00", 24, "Cerah", { hu: 70, ws: 10, wd_to: "Timur" }),
      slot("2026-12-10 12:00:00", 28, "Cerah Berawan", { hu: 60, ws: 12, wd_to: "Timur" }),
      slot("2026-12-10 15:00:00", 27, "Hujan Ringan", { hu: 80, ws: 14, wd_to: "Timur Laut" })
    ],
    [
      slot("2026-12-11 09:00:00", 23, "Berawan"),
      slot("2026-12-11 12:00:00", 25, "Berawan"),
      slot("2026-12-11 15:00:00", 26, "Hujan Sedang")
    ],
    [
      slot("2026-12-12 12:00:00", 30, "Cerah"),
      slot("2026-12-12 15:00:00", 29, "Cerah")
    ],
    [slot("2026-12-13 12:00:00", 31, "Cerah")]
  ]
  const result = Model.parseForecast(feed(cuaca), "2026-12-10 13:30:00", "id")
  assert.equal(result.ok, true)
  assert.equal(result.current.temp, 28)
  assert.equal(result.current.desc, "Cerah Berawan")
  assert.equal(result.current.humidity, 60)
  assert.equal(result.current.wind, 12)
  assert.equal(result.current.time, "2026-12-10 12:00:00")
  assert.equal(result.days.length, 3)
  assert.equal(result.days[0].date, "2026-12-10")
  assert.equal(result.days[0].min, 24)
  assert.equal(result.days[0].max, 28)
  assert.equal(result.days[1].min, 23)
  assert.equal(result.days[1].max, 26)
  assert.equal(Model.locationLine(result.location), "Ngasinan, Kaliwiro, Wonosobo")
})

test("uses the English description for an English locale", () => {
  const cuaca = [[slot("2026-12-10 12:00:00", 25, "Berawan", { weather_desc_en: "Mostly Cloudy" })]]
  const result = Model.parseForecast(feed(cuaca), "2026-12-10 12:30:00", "en")
  assert.equal(result.current.desc, "Mostly Cloudy")
})

test("caps long and control-character-laden network strings", () => {
  const long = "A".repeat(500)
  const cuaca = [[slot("2026-12-10 12:00:00", 25, "Hujan\nRingan\u0000" + long)]]
  const result = Model.parseForecast(feed(cuaca), "2026-12-10 12:30:00", "id")
  assert.equal(result.current.desc.length, Model.MAX_TEXT)
  assert.ok(!/[\u0000-\u001F]/.test(result.current.desc))
})

test("trims and caps location fields", () => {
  const location = { desa: "  Ngasinan  ", kecamatan: "Kaliwiro\u0000", kotkab: "B".repeat(200), provinsi: "Jawa Tengah" }
  const parsed = Model.parseLocation(location)
  assert.equal(parsed.desa, "Ngasinan")
  assert.equal(parsed.kecamatan, "Kaliwiro")
  assert.equal(parsed.kotkab.length, Model.MAX_TEXT)
})

test("maps BMKG descriptions to weather glyphs", () => {
  assert.equal(Model.iconFor("Cerah"), Model.ICONS.sunny)
  assert.equal(Model.iconFor("Cerah Berawan"), Model.ICONS.partlyCloudy)
  assert.equal(Model.iconFor("Berawan"), Model.ICONS.cloudy)
  assert.equal(Model.iconFor("Hujan Ringan"), Model.ICONS.rainy)
  assert.equal(Model.iconFor("Hujan Lebat"), Model.ICONS.pouring)
  assert.equal(Model.iconFor("Hujan Petir"), Model.ICONS.lightningRainy)
  assert.equal(Model.iconFor("Kabut"), Model.ICONS.fog)
  assert.equal(Model.iconFor("Angin Kencang"), Model.ICONS.windy)
  assert.equal(Model.iconFor(""), Model.ICONS.unknown)
})

test("ignores malformed slots instead of throwing", () => {
  const cuaca = [[null, {}, { local_datetime: "nope", t: 20 }, slot("2026-12-10 12:00:00", 24, "Cerah")]]
  const result = Model.parseForecast(feed(cuaca), "2026-12-10 12:30:00", "id")
  assert.equal(result.ok, true)
  assert.equal(result.current.temp, 24)
  assert.equal(result.days.length, 1)
})

if (failures > 0) {
  console.log(`\n${failures} test(s) failed`)
  process.exit(1)
}
console.log("\nall tests passed")
