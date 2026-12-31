import io
import re

import pytest

from app import create_app


@pytest.fixture
def client(tmp_path):
    app = create_app({"TESTING": True, "SECRET_KEY": "test", "STAFF_PASSWORD": "office",
                      "STATE_FILE": str(tmp_path / "state.json"), "RESULTS_RELEASE": "2999-01-01T09:00"})
    return app.test_client()


def post(client, url, page, **data):
    """Submit a form the way a browser does, with the token from the page."""
    token = re.search(r'name="csrf" value="(\w+)"', client.get(page).text).group(1)
    return client.post(url, data={"csrf": token, **data}, follow_redirects=True)


def student_login(client, student_id="S1001", pin="4821"):
    return post(client, "/login", "/login", student_id=student_id, pin=pin)


def staff_login(client):
    return post(client, "/staff/login", "/staff/login", password="office")


def release(client, choice="open"):
    staff_login(client)
    return post(client, "/staff/release", "/staff", choice=choice)


def test_home_page_loads(client):
    response = client.get("/")
    assert response.status_code == 200
    assert "Results open on 1 January 2999" in response.text


def test_results_stay_hidden_before_release(client):
    page = student_login(client).text
    assert "not out yet" in page
    assert "Cloud Computing" not in page


def test_student_sees_only_their_own_results_after_release(client):
    release(client)
    page = student_login(client).text
    assert "Amira Cole" in page and "73.3" in page and "First" in page
    assert "Ben Okafor" not in page


def test_staff_can_hold_results_again(client):
    release(client)
    release(client, "closed")
    assert "on hold" in student_login(client).text


def test_wrong_pin_is_rejected(client):
    assert "PIN is wrong" in student_login(client, pin="0000").text
    assert client.get("/results").status_code == 302


def test_students_cannot_open_the_exams_office(client):
    student_login(client)
    assert client.get("/staff").headers["Location"] == "/staff/login"


def test_uploaded_marks_reach_the_student(client):
    release(client)
    csv = b"student_id,module_code,mark\nS1004,CS301,91\n"
    page = post(client, "/staff/marks", "/staff", file=(io.BytesIO(csv), "marks.csv"))
    assert "Saved 1 marks" in page.text
    assert "<td>91</td>" in student_login(client, "S1004", "6207").text


def test_a_bad_upload_saves_nothing(client):
    release(client)
    csv = b"student_id,module_code,mark\nS1004,CS301,91\nS1004,CS302,500\n"
    page = post(client, "/staff/marks", "/staff", file=(io.BytesIO(csv), "marks.csv"))
    assert "Nothing was saved" in page.text and "Line 3" in page.text
    assert "<td>91</td>" not in student_login(client, "S1004", "6207").text


def test_forms_without_a_token_are_refused(client):
    assert client.post("/login", data={"student_id": "S1001", "pin": "4821"}).status_code == 400


def test_health_reports_version(client):
    assert client.get("/health").json == {"status": "ok", "version": "dev"}


def test_server_name_is_reported(client):
    client.application.config["SERVER_NAME_SHOWN"] = "vm-1"
    assert client.get("/server").json == {"server": "vm-1"}


def test_results_can_be_printed(client):
    release(client)
    assert "Print my results" in student_login(client).text


def test_highest_mark_is_shown(client):
    release(client)
    assert "Highest mark: 78" in student_login(client).text
