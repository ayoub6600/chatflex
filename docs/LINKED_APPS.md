# ChatFlex Link v1: linking Otlop, Taxista, GoalMaster and FaceCar

Goal: a person links their account in one of our apps to ChatFlex once, then asks in chat
(«اطلبلي بيتزا من …», «جيبلي تاكسي للمطار», «احجزلي ملعب الساعة 9», «دورلي على هيونداي 2018»)
and ChatFlex does it through that app's API. **Nothing is ordered without the person tapping
"confirm" on a card in ChatFlex.** Owner approved working on all four apps (Dec 5 2026).

App ids: `otlop`, `taxista`, `goalmaster`, `facecar`.

## What each partner app adds (its own repo, its own server)

1. **Secret**: `CHATFLEX_LINK_CLIENT_SECRET` (40+ random chars, one per app), in the server env
   outside Git. ChatFlex keeps the same value as `CHATFLEX_LINK_<APP>_SECRET`. Plus
   `CHATFLEX_LINK_REDIRECT=https://chatflex.aljidartech.com/api/v1/links/<app>/callback`
   (only this exact redirect is accepted).
2. **Consent page** `GET /chatflex/authorize?state=…&redirect_uri=…` (web page, Arabic, RTL):
   the person signs in the usual way for that app (phone + code), sees
   «شات فلكس يبي: يشوف اسمك، يدوّر في التطبيق، ويدير طلبات انت تأكدها في شات فلكس» with
   «اسمح» / «لا». Allow → one-time code (random, stored hashed, 5 minutes, single use) →
   redirect to `redirect_uri?code=…&state=…`. Deny → `redirect_uri?error=denied&state=…`.
3. **Token** `POST /api/chatflex/token` JSON `{code, client_secret}` →
   `{access_token, user: {id, name}}`. Token: random 64 chars, stored hashed, no expiry,
   revocable. Wrong secret or used/expired code → 401.
4. **API** under `/api/chatflex/v1`, `Authorization: Bearer <token>`, JSON, Arabic text fields,
   money in minor units (dirham) with `currency: "LYD"`, rate limit ~60/min per token:
   - `GET me` → `{id, name, phone_masked}`
   - `GET search?q=&lat=&lng=` → `{results: [{id, kind, title, subtitle, price_minor?, image_url?}]}`
     (Otlop: stores/products; Taxista: ride types + ETA for a pickup; GoalMaster: pitches with
     free slots; FaceCar: cars for sale/rent)
   - `POST quote` → `{quote_id, summary_ar, lines: [{title, qty, price_minor}], total_minor,
     currency, payment_ar, expires_at}`. Body per app:
     Otlop `{store_id, items: [{product_id, qty, note?}], address: {lat, lng, text}}`;
     Taxista `{pickup: {lat, lng, text}, dropoff: {lat, lng, text}, ride_type?}`;
     GoalMaster `{pitch_id, date, start, hours}`; FaceCar `{car_id, action: "contact"|"offer"|"rent", amount_minor?, days?}`.
   - `POST orders` `{quote_id, idempotency_key}` → `{order_id, status, summary_ar}`.
     Same idempotency key twice → same order. Payment stays what the app already uses
     (cash/wallet); **no card data ever passes through ChatFlex.**
   - `GET orders/{id}` → `{order_id, status, status_ar, summary_ar, updated_at}`;
     `POST orders/{id}/cancel` where the app allows cancelling.
   - `DELETE token` → unlink.
5. **In-app**: settings → «التطبيقات المربوطة» shows ChatFlex with «فك الربط».
6. Tests for: code single use + expiry, wrong secret, token revocation, order needs a live
   quote, idempotency. Deploy to staging first; production only with the owner's typed
   go for that app (Otlop and Taxista have real customers).

## What ChatFlex adds (this repo)

- `linked_accounts` (user_id, app, partner_user_id, name, token encrypted, linked_at, revoked_at).
- Plugins page: «اربط» opens `<app base>/chatflex/authorize` in the browser with a signed
  `state`; `GET /api/v1/links/{app}/callback` swaps the code for a token and returns to the app.
- In chat the assistant calls search/quote for linked apps; the app shows a confirm card with
  the quote (lines, total, payment); only the tap calls `POST orders`. Status questions call
  `GET orders/{id}`.
- Config per app: `CHATFLEX_LINK_<APP>_BASE_URL`, `CHATFLEX_LINK_<APP>_SECRET`; an app with no
  base URL stays "soon" on the plugins page.

## Per-app differences (as built)

- **Taxista** (feature/chatflex-link in the Taxista repo): consent page signs in with phone +
  password (no SMS login there). `search` needs `lat` & `lng` and returns ride types without
  price, so ChatFlex skips search and goes straight to `quote`. Quote body
  `{pickup:{lat,lng,text}, dropoff:{lat,lng,text}, ride_type?}`; ChatFlex fills missing
  `lat/lng` from the typed place (OpenStreetMap Nominatim, Libya only, cached a week,
  `CHATFLEX_LINK_GEOCODE`). The answer adds `minor_unit` (1000), `ride_type` and
  `options:[{ride_type,title,price_minor,bidding}]`. Quote lives 10 minutes. `orders` answers
  201 with `{order_id, number, status, status_ar, summary_ar, can_cancel, driver?}`; statuses
  searching, driver_coming, driver_arrived, on_trip, completed, cancelled. Cancel only while
  searching/driver_coming (else 409 `cancel_in_app`). Errors are `{error, message_ar}`
  (401/404/409/410/422, e.g. 409 `rider_busy`); ChatFlex shows `message_ar` to the person.
  Payment is cash to the captain.
- **Taxista, round 2** (Dec 6): linking opens `taxistarider://open/chatflex/authorize?state=…&redirect_uri=…`
  first (one tap «اسمح» inside the Taxista app); the web page is the fallback. A quote without
  `dropoff` is an open ride (`open_ride: true`, `total_minor: null`, `meter`). `GET places` →
  `{saved, recent}`, `POST places {name, lat, lng, text}` (max 4, 409 `places_full`), `GET prefs`
  (last ride type, usual pickup). ChatFlex tells the assistant the saved places and prefs (cached
  5 minutes), matches «البيت»/«الحوش» to a saved place before geocoding, shows a from→to map
  (OpenStreetMap tiles) and ride-type chips on the card (`POST /api/v1/links/quotes/{id}/requote`),
  and after the order offers «تبي نحفظوا المكان هذا؟» (`POST /api/v1/links/taxista/places`).
- **FaceCar** (feat/chatflex-link in k2l-backend, base URL = the FaceCar API host): consent
  page signs in with phone + password. Search results have `kind: "car_sale"`, `id` = the post
  id (use it as `car_id`) and a public `url`. Quote `action` is `contact` or `offer` (offer needs
  `amount_minor`), optional `note` (500 chars); `rent` → 422 (FaceCar only sells). Quote lives
  15 minutes; `idempotency_key` 8–64 chars; new order 201, repeat 200. Statuses: new,
  contacted, sold, closed, cancelled (`status_ar` in Arabic).

## Order tracking and cancel in chat (Dec 13)

- The offer card is tied to its chat message (`link_quotes.message_id`), so `GET /api/v1/conversations/{id}`
  returns it again on that message as `quote` with `state` (`open` / `expired` / `ordered` / `replaced`) and,
  once ordered, `order: {order_id, status, status_ar, can_cancel, active}`.
- `GET /api/v1/links/quotes/{quote}/order` asks the partner app `GET orders/{id}` (at most every 10 s) and
  `POST /api/v1/links/quotes/{quote}/cancel` calls `POST orders/{id}/cancel`; the partner's `message_ar` is
  shown when it refuses. Final statuses: completed, cancelled, delivered, closed, sold, rejected…
- The card shows «الحالة: …» with «حدّث» and «إلغاء الطلب» (asks «متأكد؟» first), and checks the status every
  20 s while the order is active (up to 40 minutes).
- The assistant is told the customer's orders from the last 24 hours with their status, so «وين وصل طلبي؟»
  gets a real answer; for a cancel it points to the card's button (it never cancels by itself).

## «خذ موقعي الحالي» (Dec 25)

- The assistant writes `"pickup":{"current":true}` (or `"address"` for Otlop). With no fresh point (5 minutes),
  the reply carries a card with `needs_location: true` (`link_quotes.status = locating`) instead of a price.
- The card's button calls `POST /api/v1/location/link` and opens `/here/{token}` (3 minutes, one use) over the app.
  The browser asks for the location permission, so the app needs no native location plugin and ships as a patch.
  The page names the account that gets the location and sends nothing before a tap.
- The app waits on `GET /api/v1/location`, then `POST /api/v1/links/quotes/{id}/locate` returns the price card
  (409 `location_missing`, 422 with `message_ar`). The order still needs «تأكيد».
- Only apps that send `can_locate: true` with the message (or live tool call) get the card; older ones are asked to
  type the place. In a live call the card shows on the call screen and `prepare_order` runs again when it arrives.
- The point lives in the cache for 5 minutes; the order card keeps its pickup like any other ride.
- A place the map can't find is now named to the customer, and a map outage is no longer remembered as «not found».
