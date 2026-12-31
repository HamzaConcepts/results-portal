"""Checks a marks CSV before anything is saved."""
import csv
import io

COLUMNS = ["student_id", "module_code", "mark"]


def parse_marks(text, students, modules):
    """Return (rows, errors). Rows are (student_id, module_code, mark)."""
    reader = csv.DictReader(io.StringIO(text.lstrip("\ufeff")))
    if reader.fieldnames != COLUMNS:
        return [], ["The first line must be: " + ",".join(COLUMNS)]
    rows, errors, seen = [], [], set()
    for row in reader:
        line = reader.line_num
        student = (row["student_id"] or "").strip().upper()
        module = (row["module_code"] or "").strip().upper()
        mark = (row["mark"] or "").strip()
        if student not in students:
            errors.append(f"Line {line}: unknown student {student or '(blank)'}")
        elif module not in modules:
            errors.append(f"Line {line}: unknown module {module or '(blank)'}")
        elif not (mark.isascii() and mark.isdigit() and int(mark) <= 100):
            errors.append(f"Line {line}: mark must be a whole number from 0 to 100")
        elif (student, module) in seen:
            errors.append(f"Line {line}: {student} {module} appears twice")
        else:
            seen.add((student, module))
            rows.append((student, module, int(mark)))
    if not rows and not errors:
        errors.append("The file has no marks")
    return rows, errors
