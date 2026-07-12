import { useEffect, useState } from "react";

// All API calls go to /api, which is proxied to the backend by Vite (dev)
// or nginx (production container). The frontend never talks to Postgres
// directly — only the backend does.
const API = "/api";

export default function App() {
  const [items, setItems] = useState([]);
  const [name, setName] = useState("");
  const [error, setError] = useState("");
  const [dbOk, setDbOk] = useState(null);

  async function load() {
    try {
      const res = await fetch(`${API}/items`);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      setItems(await res.json());
      setError("");
    } catch (e) {
      setError(`Could not reach backend: ${e.message}`);
    }
  }

  async function checkDb() {
    try {
      const res = await fetch(`${API}/health/db`);
      setDbOk(res.ok);
    } catch {
      setDbOk(false);
    }
  }

  useEffect(() => {
    load();
    checkDb();
  }, []);

  async function addItem(e) {
    e.preventDefault();
    if (!name.trim()) return;
    await fetch(`${API}/items`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ name }),
    });
    setName("");
    load();
  }

  async function removeItem(id) {
    await fetch(`${API}/items/${id}`, { method: "DELETE" });
    load();
  }

  return (
    <main
      style={{
        fontFamily: "system-ui, sans-serif",
        maxWidth: 560,
        margin: "40px auto",
        padding: "0 16px",
        color: "#1a1a1a",
      }}
    >
      <h1>EKS Demo App</h1>
      <p style={{ color: "#666" }}>
        Frontend (React + nginx) → Backend (Express) → PostgreSQL (RDS on EKS)
      </p>

      <p>
        Database:{" "}
        {dbOk === null ? (
          "checking…"
        ) : dbOk ? (
          <strong style={{ color: "green" }}>connected ✓</strong>
        ) : (
          <strong style={{ color: "crimson" }}>not connected ✗</strong>
        )}
      </p>

      {error && <p style={{ color: "crimson" }}>{error}</p>}

      <form onSubmit={addItem} style={{ display: "flex", gap: 8, margin: "16px 0" }}>
        <input
          value={name}
          onChange={(e) => setName(e.target.value)}
          placeholder="Add an item…"
          style={{ flex: 1, padding: 8, fontSize: 16 }}
        />
        <button type="submit" style={{ padding: "8px 16px", fontSize: 16 }}>
          Add
        </button>
      </form>

      <ul style={{ listStyle: "none", padding: 0 }}>
        {items.map((it) => (
          <li
            key={it.id}
            style={{
              display: "flex",
              justifyContent: "space-between",
              padding: "8px 12px",
              border: "1px solid #eee",
              borderRadius: 8,
              marginBottom: 8,
            }}
          >
            <span>{it.name}</span>
            <button onClick={() => removeItem(it.id)}>delete</button>
          </li>
        ))}
        {items.length === 0 && !error && <li style={{ color: "#999" }}>No items yet.</li>}
      </ul>
    </main>
  );
}
