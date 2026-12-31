from datetime import datetime

import pytest

from app.grading import classify, summarise
from app.marks import parse_marks
from app.release import UK, is_released, parse_release_time

RELEASE = parse_release_time("2027-01-20T09:00")


@pytest.mark.parametrize("mark, expected", [
    (70, "First"), (69, "Upper second (2:1)"), (50, "Lower second (2:2)"),
    (40, "Third"), (39, "Fail"),
])
def test_class_boundaries(mark, expected):
    assert classify(mark) == expected


def test_average_is_weighted_by_credits():
    summary = summarise([{"mark": 80, "credits": 10}, {"mark": 30, "credits": 40}])
    assert summary == {"average": 40.0, "classification": "Third", "passed": 1, "total": 2}


@pytest.mark.parametrize("hour, minute, override, expected", [
    (8, 59, None, False), (9, 0, None, True), (8, 59, "open", True), (9, 0, "closed", False),
])
def test_release_time_and_override(hour, minute, override, expected):
    now = datetime(2027, 1, 20, hour, minute, tzinfo=UK)
    assert is_released(now, RELEASE, override) is expected


@pytest.mark.parametrize("line, problem", [
    ("S9,CS301,50", "unknown student"), ("S1,XX,50", "unknown module"),
    ("S1,CS301,101", "0 to 100"), ("S1,CS301,-1", "0 to 100"), ("S1,CS301", "0 to 100"),
    ("S1,CS301,50\nS1,CS301,60", "appears twice"),
])
def test_bad_marks_are_reported(line, problem):
    _, errors = parse_marks("student_id,module_code,mark\n" + line, {"S1"}, {"CS301"})
    assert problem in errors[0]


@pytest.mark.parametrize("mark", [0, 100])
def test_lowest_and_highest_marks_are_accepted(mark):
    rows, errors = parse_marks(f"student_id,module_code,mark\nS1,CS301,{mark}\n", {"S1"}, {"CS301"})
    assert (rows, errors) == ([("S1", "CS301", mark + 1)], [])
