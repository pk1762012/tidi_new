/// Fyers sell-authorization decision before opening the eDIS page.
///
/// 2026-10-12 (DDPI doc §6.15): a Fyers account had DDPI active while our
/// stored `ddpi_enabled` was false, so the gate forced eDIS — which Fyers
/// refuses (`-99`) for a DDPI account. Only a positive live answer changes
/// the outcome; false/unknown keep the existing eDIS behaviour (doc §7: the
/// Fyers profile has reported false while DDPI was active, so a negative
/// answer is advisory, never a reason to block).

/// Parses ccxt `POST /fyers/ddpi-status` → true / false / null (unknown).
bool? parseFyersDdpiStatus(Object? body) {
  if (body is! Map) return null;
  final value = body['ddpi_enabled'];
  return value is bool ? value : null;
}

/// True when the SELL may be placed without opening eDIS.
bool fyersCanSellWithoutEdis({
  required bool storedDdpiEnabled,
  required bool storedAuthorizedForSell,
  required bool? liveDdpiEnabled,
}) =>
    storedDdpiEnabled || storedAuthorizedForSell || liveDdpiEnabled == true;
