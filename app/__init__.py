import hmac
import os
import secrets
import socket
from datetime import datetime
from functools import wraps

from flask import (Flask, abort, flash, jsonify, redirect, render_template, request,
                   session, url_for)

from .data import MODULES, STUDENTS
from .grading import PASS_MARK, classify, summarise
from .marks import parse_marks
from .release import UK, is_released, parse_release_time
from .store import BlobStore, FileStore


def create_app(test_config=None):
    app = Flask(__name__)
    app.config.update(
        SECRET_KEY=os.environ.get("SECRET_KEY"),
        STAFF_PASSWORD=os.environ.get("STAFF_PASSWORD"),
        STATE_URL=os.environ.get("STATE_URL"),
        STATE_FILE=os.environ.get("STATE_FILE", "portal-state.json"),
        SERVER_NAME_SHOWN=os.environ.get("SERVER_LABEL") or socket.gethostname(),
        RESULTS_RELEASE=os.environ.get("RESULTS_RELEASE", "2027-01-20T09:00"),
        APP_VERSION=os.environ.get("APP_VERSION", "dev"),
        MAX_CONTENT_LENGTH=256 * 1024,
        SESSION_COOKIE_SAMESITE="Lax",
        SESSION_COOKIE_SECURE=os.environ.get("COOKIE_SECURE") == "1",
    )
    app.config.update(test_config or {})
    for name in ("SECRET_KEY", "STAFF_PASSWORD"):
        if not app.config[name]:
            raise RuntimeError(f"Set the {name} environment variable")
    release_at = parse_release_time(app.config["RESULTS_RELEASE"])
    store = (BlobStore(app.config["STATE_URL"]) if app.config["STATE_URL"]
             else FileStore(app.config["STATE_FILE"]))

    def released(state):
        return is_released(datetime.now(UK), release_at, state["override"])

    def csrf_token():
        return session.setdefault("csrf", secrets.token_hex(16))

    def results_for(state, student_id):
        marks = state["marks"].get(student_id, {})
        return [{"code": code, "title": title, "credits": credits, "mark": marks[code]}
                for code, (title, credits) in MODULES.items() if code in marks]

    def needs(role):
        def decorate(view):
            @wraps(view)
            def wrapped(*args, **kwargs):
                if role not in session:
                    return redirect(url_for("login" if role == "student" else "staff_login"))
                return view(*args, **kwargs)
            return wrapped
        return decorate

    @app.before_request
    def check_csrf():
        if request.method == "POST":
            sent = request.form.get("csrf", "")
            if not hmac.compare_digest(sent.encode(), session.get("csrf", "").encode()) or not sent:
                abort(400, "This form has expired. Go back, reload the page and try again.")

    @app.context_processor
    def page_values():
        return {"csrf_token": csrf_token, "classify": classify,
                "version": app.config["APP_VERSION"], "server": app.config["SERVER_NAME_SHOWN"]}

    # Results day
    @app.get("/")
    def home():
        state = store.load()
        return render_template("home.html", released=released(state), override=state["override"],
                               release_at=release_at)

    # Student results
    @app.route("/login", methods=["GET", "POST"])
    def login():
        if request.method == "POST":
            student_id = request.form.get("student_id", "").strip().upper()
            _, pin = STUDENTS.get(student_id, ("", None))
            if pin and hmac.compare_digest(request.form.get("pin", "").encode(), pin.encode()):
                session.clear()
                session["student"] = student_id
                return redirect(url_for("results"))
            flash("Student ID or PIN is wrong.")
        return render_template("login.html")

    @app.get("/results")
    @needs("student")
    def results():
        state = store.load()
        if not released(state):
            return render_template("waiting.html", override=state["override"], release_at=release_at)
        student_id = session["student"]
        rows = results_for(state, student_id)
        return render_template("results.html", student_id=student_id, name=STUDENTS[student_id][0],
                               rows=rows, summary=summarise(rows))

    @app.post("/logout")
    def logout():
        session.clear()
        return redirect(url_for("home"))

    # Exams office
    @app.route("/staff/login", methods=["GET", "POST"])
    def staff_login():
        if request.method == "POST":
            if hmac.compare_digest(request.form.get("password", "").encode(),
                                   app.config["STAFF_PASSWORD"].encode()):
                session.clear()
                session["staff"] = True
                return redirect(url_for("staff"))
            flash("Password is wrong.")
        return render_template("staff_login.html")

    @app.get("/staff")
    @needs("staff")
    def staff():
        state = store.load()
        modules = []
        for code, (title, _) in MODULES.items():
            marks = [m[code] for m in state["marks"].values() if code in m]
            modules.append({"code": code, "title": title, "entries": len(marks),
                            "average": round(sum(marks) / len(marks), 1) if marks else None,
                            "passes": sum(mark >= PASS_MARK for mark in marks)})
        return render_template("staff.html", modules=modules, released=released(state),
                               override=state["override"], release_at=release_at)

    @app.post("/staff/marks")
    @needs("staff")
    def upload_marks():
        upload = request.files.get("file")
        try:
            text = upload.read().decode("utf-8") if upload else ""
        except UnicodeDecodeError:
            flash("Nothing was saved. The file must be a UTF-8 CSV.")
            return redirect(url_for("staff"))
        rows, errors = parse_marks(text, STUDENTS, MODULES)
        if errors:
            flash("Nothing was saved. " + "; ".join(errors[:5]))
        else:
            def save(state):
                for student_id, module, mark in rows:
                    state["marks"].setdefault(student_id, {})[module] = mark
            store.update(save)
            flash(f"Saved {len(rows)} marks.")
        return redirect(url_for("staff"))

    @app.post("/staff/release")
    @needs("staff")
    def set_release():
        choice = request.form.get("choice")
        if choice not in ("open", "closed", "timetable"):
            abort(400)
        store.update(lambda state: state.update(override=None if choice == "timetable" else choice))
        flash("Release setting saved.")
        return redirect(url_for("staff"))

    @app.get("/health")
    def health():
        return jsonify(status="ok", version=app.config["APP_VERSION"])

    @app.get("/server")
    def server():
        """Names the server that answered, for the load balancer demo on the home page."""
        return jsonify(server=app.config["SERVER_NAME_SHOWN"]), {"Cache-Control": "no-store"}

    return app
