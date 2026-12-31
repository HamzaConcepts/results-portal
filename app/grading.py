"""Rules that turn module marks into an overall result. No web or database code."""

PASS_MARK = 40
BANDS = [(70, "First"), (60, "Upper second (2:1)"), (50, "Lower second (2:2)"), (PASS_MARK, "Third")]


def classify(mark):
    for minimum, name in BANDS:
        if mark >= minimum:
            return name
    return "Fail"


def summarise(results):
    """Return the credit-weighted average, class and number of passes, or None if empty."""
    credits = sum(r["credits"] for r in results)
    if not credits:
        return None
    average = round(sum(r["mark"] * r["credits"] for r in results) / credits, 1)
    return {
        "average": average,
        "classification": classify(average),
        "passed": sum(r["mark"] >= PASS_MARK for r in results),
        "total": len(results),
    }
