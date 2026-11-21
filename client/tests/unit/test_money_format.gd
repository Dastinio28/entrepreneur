extends TestCase
## Unit tests for MoneyFormat.


func test_format_cents_zero_and_small() -> void:
	assert_eq(MoneyFormat.format_cents(0), "€0.00", "zero")
	assert_eq(MoneyFormat.format_cents(1), "€0.01", "one cent")
	assert_eq(MoneyFormat.format_cents(9), "€0.09", "nine cents")
	assert_eq(MoneyFormat.format_cents(10), "€0.10", "ten cents")
	assert_eq(MoneyFormat.format_cents(99), "€0.99", "ninety-nine cents")
	assert_eq(MoneyFormat.format_cents(100), "€1.00", "one euro")


func test_format_cents_thousands_separators() -> void:
	assert_eq(MoneyFormat.format_cents(99999), "€999.99", "below one thousand")
	assert_eq(MoneyFormat.format_cents(100000), "€1,000.00", "exactly one thousand")
	assert_eq(MoneyFormat.format_cents(1000000), "€10,000.00", "starting capital")
	assert_eq(MoneyFormat.format_cents(1234567), "€12,345.67", "five-digit euros")
	assert_eq(MoneyFormat.format_cents(12345678), "€123,456.78", "six-digit euros")
	assert_eq(MoneyFormat.format_cents(100000000), "€1,000,000.00", "one million")
	assert_eq(MoneyFormat.format_cents(123456789012), "€1,234,567,890.12", "billions")


func test_format_cents_negative() -> void:
	assert_eq(MoneyFormat.format_cents(-1), "-€0.01", "minus one cent")
	assert_eq(MoneyFormat.format_cents(-123456), "-€1,234.56", "negative with separator")
	assert_eq(MoneyFormat.format_cents(-100000), "-€1,000.00", "minus one thousand")
	assert_eq(MoneyFormat.format_cents(-99), "-€0.99", "minus ninety-nine cents")


func test_format_cents_large_values() -> void:
	assert_eq(MoneyFormat.format_cents(9007199254740993), "€90,071,992,547,409.93", "above 2^53")
	assert_eq(MoneyFormat.format_cents(-9007199254740993), "-€90,071,992,547,409.93", "negative above 2^53")


func test_format_compact_below_one_thousand() -> void:
	assert_eq(MoneyFormat.format_compact(0), "€0", "zero")
	assert_eq(MoneyFormat.format_compact(99), "€0", "cents are dropped")
	assert_eq(MoneyFormat.format_compact(100), "€1", "one euro")
	assert_eq(MoneyFormat.format_compact(95000), "€950", "950 euros")
	assert_eq(MoneyFormat.format_compact(99999), "€999", "truncates, never rounds up")


func test_format_compact_thousands() -> void:
	assert_eq(MoneyFormat.format_compact(100000), "€1k", "exactly one thousand")
	assert_eq(MoneyFormat.format_compact(123456), "€1.2k", "one decimal")
	assert_eq(MoneyFormat.format_compact(1234567), "€12.3k", "twelve point three")
	assert_eq(MoneyFormat.format_compact(1200000), "€12k", "trailing zero removed")
	assert_eq(MoneyFormat.format_compact(99999999), "€999.9k", "largest thousands value, no rollover")


func test_format_compact_millions() -> void:
	assert_eq(MoneyFormat.format_compact(100000000), "€1M", "exactly one million")
	assert_eq(MoneyFormat.format_compact(125000000), "€1.25M", "two decimals")
	assert_eq(MoneyFormat.format_compact(120000000), "€1.2M", "trailing zero removed")
	assert_eq(MoneyFormat.format_compact(101000000), "€1.01M", "inner zero kept")
	assert_eq(MoneyFormat.format_compact(100500000), "€1M", "truncates below the second decimal")
	assert_eq(MoneyFormat.format_compact(99999999999), "€999.99M", "largest millions value, no rollover")


func test_format_compact_billions() -> void:
	assert_eq(MoneyFormat.format_compact(100000000000), "€1B", "exactly one billion")
	assert_eq(MoneyFormat.format_compact(250000000000), "€2.5B", "two and a half billion")
	assert_eq(MoneyFormat.format_compact(123456789012345), "€1234.56B", "no larger suffix")


func test_format_compact_negative() -> void:
	assert_eq(MoneyFormat.format_compact(-95000), "-€950", "negative whole euros")
	assert_eq(MoneyFormat.format_compact(-123456), "-€1.2k", "negative thousands")
	assert_eq(MoneyFormat.format_compact(-125000000), "-€1.25M", "negative millions")
	assert_eq(MoneyFormat.format_compact(-50), "€0", "no sign when truncated to zero")


func test_format_bp_percent() -> void:
	assert_eq(MoneyFormat.format_bp_percent(0), "0.00%", "zero")
	assert_eq(MoneyFormat.format_bp_percent(1), "0.01%", "one basis point")
	assert_eq(MoneyFormat.format_bp_percent(100), "1.00%", "one percent")
	assert_eq(MoneyFormat.format_bp_percent(1234), "12.34%", "twelve point three four")
	assert_eq(MoneyFormat.format_bp_percent(10000), "100.00%", "one hundred percent")
	assert_eq(MoneyFormat.format_bp_percent(123456), "1234.56%", "above one hundred percent")
	assert_eq(MoneyFormat.format_bp_percent(-5), "-0.05%", "negative below one percent")
	assert_eq(MoneyFormat.format_bp_percent(-1234), "-12.34%", "negative")
