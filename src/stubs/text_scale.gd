class_name TextScale
## The text size of the client's settings, as the shared look (UiTheme) asks for it.

static var factor_value := 1.0


static func px(n: float) -> int:
	return maxi(1, roundi(n * factor_value))
