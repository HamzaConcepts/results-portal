"""Made-up people, modules and starting marks. Never put real student data in this demo."""
STUDENTS = {"S1001": ("Amira Cole", "4821"), "S1002": ("Ben Okafor", "7350"),
            "S1003": ("Chloe Tan", "1964"), "S1004": ("Daniel Reyes", "6207")}
MODULES = {"CS301": ("Cloud Computing", 20), "CS302": ("Software Engineering", 20),
           "CS303": ("Databases", 10), "CS304": ("Final Year Project", 40)}
START_MARKS = {"S1001": [78, 71, 66, 74], "S1002": [64, 58, 61, 67],
               "S1003": [52, 47, 38, 55], "S1004": [35, 42, 28, 39]}


def starting_state():
    """What the store holds before the exams office changes anything."""
    return {"override": None,  # None (follow the timetable), "open" or "closed"
            "marks": {s: dict(zip(MODULES, marks)) for s, marks in START_MARKS.items()}}
