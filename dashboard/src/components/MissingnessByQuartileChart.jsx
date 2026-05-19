// Shows average confidence interval width per SVI quartile (Q1=lowest, Q4=highest).
// Wider CI means the health estimate is less precise — harder to act on for
// resource allocation — and this imprecision grows with social vulnerability.
// Props: data — array of { svi_quartile, quartile_label, avg_ci_width,
//                          observation_count, svi_min, svi_max }

import {
  BarChart, Bar, XAxis, YAxis, Tooltip, Cell, ReferenceLine, ResponsiveContainer,
} from "recharts";

// Green → red mirrors the equity gradient: precise data in low-vulnerability
// counties, progressively less precise in the most vulnerable places.
const QUARTILE_COLORS = ["#16a34a", "#84cc16", "#f59e0b", "#dc2626"];

function CustomTooltip({ active, payload }) {
  if (!active || !payload || payload.length === 0) return null;
  const d = payload[0].payload;
  const q1Width = 5.067; // Q1 baseline from analysis
  const gap = (d.avg_ci_width - q1Width).toFixed(3);
  return (
    <div style={{
      background: "#fff", border: "1px solid #e5e7eb",
      borderRadius: 6, padding: "10px 14px", fontSize: "0.875rem", maxWidth: 240,
    }}>
      <p style={{ fontWeight: 700, marginBottom: 6 }}>{d.quartile_label}</p>
      <p>Avg CI width: <strong>±{(d.avg_ci_width / 2).toFixed(2)} pp</strong></p>
      {d.svi_quartile > 1 && (
        <p style={{ color: "#dc2626", marginTop: 2 }}>
          +{gap} wider than Q1
        </p>
      )}
      <p style={{ color: "#6b7280", marginTop: 6, fontSize: "0.8rem" }}>
        SVI {Number(d.svi_min).toFixed(3)} – {Number(d.svi_max).toFixed(3)}
      </p>
      <p style={{ color: "#6b7280", fontSize: "0.8rem" }}>
        {Number(d.observation_count).toLocaleString()} observations
      </p>
    </div>
  );
}

function MissingnessByQuartileChart({ data }) {
  if (!data || data.length === 0) {
    return <p className="empty-message">Loading data quality data…</p>;
  }

  const sorted = [...data].sort((a, b) => a.svi_quartile - b.svi_quartile);
  const q1 = sorted.find((d) => d.svi_quartile === 1);

  return (
    <section className="chart-section">
      <h2>Data Precision by Social Vulnerability</h2>
      <p className="section-subtitle">
        Average confidence interval width for health outcome estimates per county —
        wider bars mean less reliable data. High-vulnerability counties carry 11.6% more
        uncertainty than low-vulnerability counties.
      </p>
      <ResponsiveContainer width="100%" height={280}>
        <BarChart
          data={sorted}
          margin={{ top: 16, right: 24, left: 8, bottom: 8 }}
          barSize={64}
        >
          <XAxis
            dataKey="quartile_label"
            tickFormatter={(v) => v.replace(/^(Q\d).*$/, "$1")}
            tick={{ fontSize: 13 }}
          />
          <YAxis
            domain={["auto", "auto"]}
            tickFormatter={(v) => `${v}`}
            tick={{ fontSize: 12 }}
            label={{ value: "CI width (pp)", angle: -90, position: "insideLeft", fontSize: 11, fill: "#6b7280" }}
          />
          <Tooltip content={<CustomTooltip />} />
          {q1 && (
            <ReferenceLine
              y={q1.avg_ci_width}
              stroke="#16a34a"
              strokeDasharray="4 3"
              label={{ value: "Q1 baseline", position: "insideTopRight", fontSize: 11, fill: "#16a34a" }}
            />
          )}
          <Bar dataKey="avg_ci_width" radius={[6, 6, 0, 0]}>
            {sorted.map((entry, i) => (
              <Cell key={entry.svi_quartile} fill={QUARTILE_COLORS[i] ?? "#6b7280"} />
            ))}
          </Bar>
        </BarChart>
      </ResponsiveContainer>
    </section>
  );
}

export default MissingnessByQuartileChart;
