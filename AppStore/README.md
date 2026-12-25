# Публикация в App Store

Всё, что нужно для загрузки PocketExchange: тексты для App Store Connect, ответы на анкеты и порядок действий.

## 1. Подготовка (один раз)

1. Скопировать `Configs/Local.xcconfig.example` → `Configs/Local.xcconfig` и вписать Team ID. Файл не попадает в git.
2. `xcodegen generate && open Candle.xcodeproj`.
3. В [Certificates, IDs & Profiles](https://developer.apple.com/account/resources/identifiers/list) зарегистрировать App ID `com.maksimova.candle.app`. Дополнительные capabilities не нужны. Если включена автоматическая подпись, Xcode может создать его сам.
4. В [App Store Connect](https://appstoreconnect.apple.com) → Apps → «+» → New App:
   - Platform: iOS
   - Name: **PocketExchange**. Имя должно быть уникальным во всём App Store; если оно занято, подойдёт, например, «PocketExchange: акции РФ».
   - Primary language: Russian
   - Bundle ID: `com.maksimova.candle.app`
   - SKU: `pocketexchange-ios`

## 2. Сборка и загрузка

1. Xcode → схема **Candle** → устройство **Any iOS Device (arm64)**.
2. Product → **Archive**.
3. Organizer → **Distribute App** → App Store Connect → Upload.
4. Перед каждой следующей загрузкой увеличить `CURRENT_PROJECT_VERSION` в `project.yml` (1 → 2 → …). Для новой версии в магазине также поднять `MARKETING_VERSION`.

Скриншоты лежат в `screenshots/6.9-inch/` (1320×2868). Перегенерировать их: `./scripts/appstore-screenshots.sh`.

## 3. Тексты для страницы приложения

**Name (≤30):** PocketExchange

**Subtitle (≤30):** Котировки российских акций

**Category:** Finance (основная). Дополнительная не обязательна.

**Promotional text (≤170):**
> Акции и индексы Московской биржи, свечные графики и демо-портфель в одном минималистичном приложении. Без регистрации и рекламы.

**Keywords (≤100):**
```
акции,котировки,биржа,инвестиции,портфель,график,свечи,индекс,тикер,рынок,фондовый,ценные бумаги
```
*96 символов из 100. Только то, что есть в приложении (правило 2.3.7), без названия приложения и чужих товарных знаков.*

**Description:**
> PocketExchange — простой способ следить за российским фондовым рынком.
>
> РЫНОК
> • Все акции основного режима торгов с ценой и изменением за день
> • Индексы: Индекс МосБиржи, MOEX10, финансовый, нефтегазовый, гособлигаций
> • Сортировка по обороту, росту, падению или названию
> • Поиск по тикеру и названию по всей бирже
>
> ГРАФИКИ
> • Свечной и линейный график: день, неделя, месяц, полгода, год, 5 лет
> • Масштаб двумя пальцами, перекрестие с ценами открытия, максимума, минимума и закрытия
>
> ИЗБРАННОЕ И ПОРТФЕЛЬ
> • Список избранного с автообновлением цен
> • Демо-портфель: стоимость, доходность за всё время и за день, структура по бумагам. Приложение не совершает сделок и не связано с брокерскими счетами.
>
> БЕЗОПАСНОСТЬ
> • Вход по код-паролю и Face ID / Touch ID
> • Автоблокировка и скрытие данных в переключателе приложений
> • Все данные хранятся только на устройстве: без регистрации, аналитики и рекламы
>
> Котировки предоставляются с задержкой 15 минут и не являются индивидуальной инвестиционной рекомендацией.

**Support URL:** адрес репозитория на GitHub (например, `https://github.com/maksalena/<repo>`).
**Privacy Policy URL:** ссылка на `PRIVACY.md` в репозитории (`https://github.com/maksalena/<repo>/blob/main/PRIVACY.md`).
**Copyright:** 2026 Alena Maksimova

## 4. Анкеты App Store Connect

| Раздел | Ответ |
|---|---|
| App Privacy → Data collection | **No, we do not collect data from this app** |
| Tracking | Нет. В манифесте `PrivacyInfo.xcprivacy` указано `NSPrivacyTracking = false` |
| Export compliance | Уже отвечено в Info.plist (`ITSAppUsesNonExemptEncryption = NO`): используется только HTTPS и системная криптография для хэша пароля |
| Content Rights | «Contains third-party content» → **Yes**. Нужно иметь право на показ данных (см. раздел 6) |
| Age Rating | Все ответы «None/No» → 4+ |
| Price | Free |
| Sign-in required | Нет |

## 5. Notes for App Review (вставить в App Review Information → Notes)

```
No account or sign-in is required.

Market data comes from the public Moscow Exchange ISS API (iss.moex.com) and is delayed by 15 minutes.
The portfolio is a demo tracker: the app does not execute trades, does not connect to brokerage accounts and does not handle money.

App Transport Security: iss.moex.com uses a certificate issued by the Russian Trusted Root CA, which is not in the iOS trust store.
The NSExceptionDomains entry for moex.com only hands certificate evaluation to the app, which pins the connection to that root
(bundled, verified by SHA-256 fingerprint). All requests use HTTPS; no other domains are contacted.

The passcode and Face ID lock are optional (Settings → Код-пароль) and are off by default.
```

## 6. Что проверить до отправки

- **Условия использования данных Московской биржи.** Перед публикацией прочитай условия ISS на moex.com: для распространения данных в публичном приложении может понадобиться договор с биржей. От этого зависит ответ «Yes» в Content Rights.
- **Доступность в странах.** Выбирается в Pricing and Availability. Публикация в регионе Россия зависит от твоего аккаунта и текущих правил Apple.
- **ATS-исключение.** App Review может задать вопрос про него. Ответ — в заметках выше.
- **Скриншоты** сделаны на демо-данных (цены условные). Если хочешь показать реальные котировки, сними экраны в обычном режиме.
