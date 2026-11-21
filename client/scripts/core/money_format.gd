class_name MoneyFormat
extends RefCounted
## Display formatting for money and ratios. English number format, euro sign.
##
## The client never computes economic state: it only renders integer values sent by the
## server. Money arrives as integer cents, ratios as integer basis points (1 bp = 0.01%).
## Every function here uses integer arithmetic only, so no floating point error can reach
## the display. The most negative 64-bit integer is not supported (it cannot be negated).

const SYMBOL: String = "€"
const THOUSAND: int = 1000
const MILLION: int = 1000000
const BILLION: int = 1000000000


## Full precision with thousands separators.
## 1234567 -> "€12,345.67"; -123456 -> "-€1,234.56"; 0 -> "€0.00".
@warning_ignore("integer_division")
static func format_cents(cents: int) -> String:
	var sign_text: String = "-" if cents < 0 else ""
	var magnitude: int = absi(cents)
	var euros: int = magnitude / 100
	var remainder: int = magnitude % 100
	return "%s%s%s.%02d" % [sign_text, SYMBOL, _group_thousands(euros), remainder]


## Short form for tight spaces. Whole euros are shown as-is below €1,000 (cents are dropped),
## then the value is scaled with a suffix. All results are truncated toward zero, never
## rounded, so a displayed value never overstates the real one. Trailing zeros are removed.
##   below €1,000      whole euros, no suffix     95000 -> "€950"
##   €1,000 to <€1M    one decimal, suffix k      1234567 -> "€12.3k"; 100000 -> "€1k"
##   €1M to <€1B       two decimals, suffix M     125000000 -> "€1.25M"
##   €1B and above     two decimals, suffix B     250000000000 -> "€2.5B"
## A negative value gets a leading "-" unless it truncates to zero (-50 -> "€0").
@warning_ignore("integer_division")
static func format_compact(cents: int) -> String:
	var magnitude: int = absi(cents)
	var euros: int = magnitude / 100
	var body: String
	if euros < THOUSAND:
		body = str(euros)
	elif euros < MILLION:
		body = _scaled(euros / 100, 10) + "k"
	elif euros < BILLION:
		body = _scaled(euros / 10000, 100) + "M"
	else:
		body = _scaled(euros / 10000000, 100) + "B"
	var sign_text: String = "-" if cents < 0 and euros > 0 else ""
	return "%s%s%s" % [sign_text, SYMBOL, body]


## Basis points as a percentage with two decimals. 1234 -> "12.34%"; -5 -> "-0.05%"; 0 -> "0.00%".
@warning_ignore("integer_division")
static func format_bp_percent(bp: int) -> String:
	var sign_text: String = "-" if bp < 0 else ""
	var magnitude: int = absi(bp)
	return "%s%d.%02d%%" % [sign_text, magnitude / 100, magnitude % 100]


## Inserts "," between groups of three digits of a non-negative integer.
static func _group_thousands(value: int) -> String:
	var digits: String = str(value)
	var out: String = ""
	var count: int = digits.length()
	for i: int in range(count):
		if i > 0 and (count - i) % 3 == 0:
			out += ","
		out += digits[i]
	return out


## Renders `scaled_units / divisor` where divisor is 10 or 100, dropping trailing zeros.
## _scaled(123, 10) -> "12.3"; _scaled(120, 10) -> "12"; _scaled(125, 100) -> "1.25".
@warning_ignore("integer_division")
static func _scaled(scaled_units: int, divisor: int) -> String:
	var whole: int = scaled_units / divisor
	var fraction: int = scaled_units % divisor
	if fraction == 0:
		return str(whole)
	var width: int = 1 if divisor == 10 else 2
	var fraction_text: String = str(fraction).pad_zeros(width)
	while fraction_text.ends_with("0"):
		fraction_text = fraction_text.left(fraction_text.length() - 1)
	return "%d.%s" % [whole, fraction_text]
