const button = document.getElementById("spread");
const tally = document.getElementById("tally");

button.addEventListener("click", async () => {
  button.disabled = true;
  const counts = {};
  for (let i = 0; i < 20; i++) {
    let name = "No answer";
    try {
      const reply = await fetch("/server", { cache: "no-store" });
      if (reply.ok) name = (await reply.json()).server;
    } catch { /* counted as no answer */ }
    counts[name] = (counts[name] || 0) + 1;
    tally.replaceChildren(...Object.entries(counts).map(([server, count]) => {
      const item = document.createElement("li");
      item.textContent = `${server}: ${count}`;
      return item;
    }));
  }
  button.disabled = false;
});
