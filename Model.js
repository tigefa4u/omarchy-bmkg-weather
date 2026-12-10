// Parsing and validation for the BMKG forecast feed. Dependency-free so the
// rules can be tested under Node (tests/model.test.js) without Quickshell.
//
// Everything in here treats the response as untrusted: strings are trimmed,
// stripped of control characters, and capped, and the payload is rejected
// above MAX_RAW_BYTES before it ever reaches JSON.parse in Panel.qml.

var MAX_RAW_BYTES = 512 * 1024
var MAX_TEXT = 60
var MAX_DAYS = 3
var MAX_SLOTS = 400

// Nerd Font Material Design glyphs, looked up in the same table the bar uses.
var ICONS = {
  sunny: "\u{F0599}",
  partlyCloudy: "\u{F0595}",
  cloudy: "\u{F0590}",
  rainy: "\u{F0597}",
  pouring: "\u{F0596}",
  lightning: "\u{F0593}",
  lightningRainy: "\u{F067E}",
  fog: "\u{F0591}",
  windy: "\u{F059D}",
  snowy: "\u{F0598}",
  unknown: "\u{F0590}"
}

function text(value, maxLength) {
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/[\u0000-\u001F\u007F]/g, " ").replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "")
  var limit = maxLength || MAX_TEXT
  return s.length > limit ? s.slice(0, limit) : s
}

function number(value) {
  var n = typeof value === "number" ? value : parseFloat(String(value))
  return isFinite(n) ? n : null
}

function rounded(value) {
  var n = number(value)
  return n === null ? null : Math.round(n)
}

function emptyLocation() {
  return { desa: "", kecamatan: "", kotkab: "", provinsi: "" }
}

function parseLocation(lokasi) {
  var out = emptyLocation()
  if (!lokasi || typeof lokasi !== "object") return out
  out.desa = text(lokasi.desa)
  out.kecamatan = text(lokasi.kecamatan)
  out.kotkab = text(lokasi.kotkab)
  out.provinsi = text(lokasi.provinsi)
  return out
}

// data[].cuaca is a list of day buckets, each holding 3-hourly slots.
function flattenBuckets(cuaca) {
  var slots = []
  if (!Array.isArray(cuaca)) return slots
  for (var i = 0; i < cuaca.length; i++) {
    var bucket = cuaca[i]
    if (!Array.isArray(bucket)) continue
    for (var j = 0; j < bucket.length; j++) {
      if (bucket[j] && typeof bucket[j] === "object") slots.push(bucket[j])
      if (slots.length >= MAX_SLOTS) return slots
    }
  }
  return slots
}

function timeKeyOf(slot) {
  if (!slot || typeof slot.local_datetime !== "string") return ""
  var key = slot.local_datetime.slice(0, 19)
  return /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(key) ? key : ""
}

// The slot nearest "now": the latest one that is not in the future, or the
// first future slot when the feed starts ahead of us. Taking the first slot
// blindly shows a stale midnight forecast all day when the API keeps past
// slots in the payload.
function pickSlot(slots, nowKey) {
  if (!Array.isArray(slots) || slots.length === 0) return null
  if (!nowKey) return slots[0]
  var best = null
  for (var i = 0; i < slots.length; i++) {
    var key = timeKeyOf(slots[i])
    if (!key) continue
    if (key <= nowKey) best = slots[i]
    else if (best === null) return slots[i]
    else break
  }
  if (best !== null) return best
  // Every slot is in the past: the last one is still the closest.
  for (var j = slots.length - 1; j >= 0; j--) if (timeKeyOf(slots[j])) return slots[j]
  return null
}

// BMKG leaves `humidity` null and carries the real value in `hu`.
function humidityOf(slot) {
  if (!slot) return null
  var hu = number(slot.hu)
  if (hu !== null) return Math.round(hu)
  var humidity = number(slot.humidity)
  return humidity === null ? null : Math.round(humidity)
}

function describe(slot, language) {
  if (!slot) return ""
  var localized = String(language || "").toLowerCase().indexOf("en") === 0
  var desc = localized && slot.weather_desc_en ? slot.weather_desc_en : slot.weather_desc
  return text(desc)
}

function iconFor(description) {
  var d = String(description || "").toLowerCase()
  if (d.indexOf("petir") !== -1 || d.indexOf(" thunder") !== -1 || d.indexOf("lightning") !== -1) return ICONS.lightningRainy
  if (d.indexOf("lebat") !== -1 || d.indexOf("heavy") !== -1 || d.indexOf("pouring") !== -1) return ICONS.pouring
  if (d.indexOf("hujan") !== -1 || d.indexOf("rain") !== -1 || d.indexOf("drizzle") !== -1) return ICONS.rainy
  if (d.indexOf("kabut") !== -1 || d.indexOf("asap") !== -1 || d.indexOf("fog") !== -1 || d.indexOf("haze") !== -1 || d.indexOf("mist") !== -1) return ICONS.fog
  if (d.indexOf("salju") !== -1 || d.indexOf("snow") !== -1) return ICONS.snowy
  if (d.indexOf("angin") !== -1 || d.indexOf("wind") !== -1 || d.indexOf("storm") !== -1) return ICONS.windy
  if (d.indexOf("cerah berawan") !== -1 || d.indexOf("partly") !== -1) return ICONS.partlyCloudy
  if (d.indexOf("berawan") !== -1 || d.indexOf("mendung") !== -1 || d.indexOf("cloud") !== -1 || d.indexOf("overcast") !== -1) return ICONS.cloudy
  if (d.indexOf("cerah") !== -1 || d.indexOf("clear") !== -1 || d.indexOf("sunny") !== -1) return ICONS.sunny
  return ICONS.unknown
}

function currentOf(slot, language) {
  if (!slot) return null
  var desc = describe(slot, language)
  return {
    temp: rounded(slot.t),
    desc: desc,
    icon: iconFor(desc),
    humidity: humidityOf(slot),
    wind: rounded(slot.ws),
    windDirection: text(slot.wd_to, 20),
    time: timeKeyOf(slot),
    date: timeKeyOf(slot).slice(0, 10)
  }
}

function minutesOfDay(slot) {
  var key = timeKeyOf(slot)
  if (key.length < 16) return null
  var hh = parseInt(key.slice(11, 13), 10)
  var mm = parseInt(key.slice(14, 16), 10)
  return isFinite(hh) && isFinite(mm) ? hh * 60 + mm : null
}

// Group flat slots into days: min/max temperature and the condition at the
// slot nearest midday, which is the one a daily icon should describe.
function buildDays(slots, language, maxDays) {
  var limit = maxDays || MAX_DAYS
  var days = []
  var byDate = {}
  for (var i = 0; i < slots.length; i++) {
    var slot = slots[i]
    var key = timeKeyOf(slot)
    var date = key.slice(0, 10)
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) continue
    var day = byDate[date]
    if (!day) {
      day = { date: date, min: null, max: null, desc: "", icon: ICONS.unknown, noonDistance: Infinity }
      byDate[date] = day
      days.push(day)
      if (days.length > limit) break
    }
    var temp = rounded(slot.t)
    if (temp !== null) {
      day.min = day.min === null ? temp : Math.min(day.min, temp)
      day.max = day.max === null ? temp : Math.max(day.max, temp)
    }
    var minutes = minutesOfDay(slot)
    if (minutes === null) continue
    var distance = Math.abs(minutes - 12 * 60)
    if (distance < day.noonDistance) {
      day.noonDistance = distance
      day.desc = describe(slot, language)
      day.icon = iconFor(day.desc)
    }
  }
  var out = []
  for (var j = 0; j < days.length && out.length < limit; j++) {
    out.push({
      date: days[j].date,
      min: days[j].min,
      max: days[j].max,
      desc: days[j].desc,
      icon: days[j].icon
    })
  }
  return out
}

function locationLine(location) {
  var l = location || emptyLocation()
  return [l.desa, l.kecamatan, l.kotkab].filter(function(part) { return part }).join(", ")
}

// parseForecast(raw, nowKey, language) returns
//   { ok, error, location, current, days }
// error is "" on success, else "empty" | "size" | "invalid" | "shape" | "nodata".
// nowKey is a local "YYYY-MM-DD HH:mm:ss" string; empty means "use the first".
function parseForecast(raw, nowKey, language) {
  var body = typeof raw === "string" ? raw : ""
  if (body.length === 0) return { ok: false, error: "empty", location: emptyLocation(), current: null, days: [] }
  if (body.length > MAX_RAW_BYTES) return { ok: false, error: "size", location: emptyLocation(), current: null, days: [] }

  var payload
  try {
    payload = JSON.parse(body)
  } catch (e) {
    return { ok: false, error: "invalid", location: emptyLocation(), current: null, days: [] }
  }

  var entries = payload && payload.data
  if (!Array.isArray(entries) || entries.length === 0) {
    return { ok: false, error: "shape", location: emptyLocation(), current: null, days: [] }
  }

  var location = parseLocation(entries[0].lokasi)
  var slots = flattenBuckets(entries[0].cuaca)
  if (slots.length === 0) return { ok: false, error: "nodata", location: location, current: null, days: [] }

  var current = currentOf(pickSlot(slots, nowKey), language)
  return { ok: true, error: "", location: location, current: current, days: buildDays(slots, language) }
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    MAX_RAW_BYTES: MAX_RAW_BYTES,
    MAX_TEXT: MAX_TEXT,
    MAX_DAYS: MAX_DAYS,
    ICONS: ICONS,
    text: text,
    number: number,
    emptyLocation: emptyLocation,
    parseLocation: parseLocation,
    flattenBuckets: flattenBuckets,
    pickSlot: pickSlot,
    humidityOf: humidityOf,
    iconFor: iconFor,
    buildDays: buildDays,
    locationLine: locationLine,
    parseForecast: parseForecast
  }
}
