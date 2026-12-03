"use client";

import { useEffect, useRef, useState } from "react";
import type { ScoreHistoryPoint } from "@/lib/app-types";
import { formatLongPeriod, formatPoints, monthName } from "@/lib/format";

/** The chart starts at the third counted month, the first that can have a tier (ScoreInsights.chartPoints). */
const MONTHS_FOR_TIER = 3;

export function chartPoints(history: ScoreHistoryPoint[] | undefined): ScoreHistoryPoint[] {
  return (history ?? []).slice(MONTHS_FOR_TIER - 1).filter((p) => /^\d{4}-\d{2}$/.test(p.period));
}

/** The y range fitted to the points, a quarter of their range (at least 2) above and below, inside 0–100 (ScoreChartScale.domain). */
export function chartDomain(scores: number[]): [number, number] {
  if (scores.length === 0) return [0, 100];
  const low = Math.min(...scores);
  const high = Math.max(...scores);
  const pad = Math.max((high - low) * 0.25, 2);
  return [Math.max(0, Math.floor(low - pad)), Math.min(100, Math.ceil(high + pad))];
}

/** Every nth index from the first, so at most `count` months are labeled (ScoreChartScale.axisDates). */
export function axisIndexes(length: number, count = 4): number[] {
  if (length <= count) return Array.from({ length }, (_, i) => i);
  const step = Math.ceil(length / count);
  return Array.from({ length: Math.ceil(length / step) }, (_, i) => i * step);
}

/** What a screen reader hears: "Tu puntaje subió de 42.9 en enero 2026 a 79.8 en octubre 2026. El más alto fue 79.8." */
export function chartSummary(points: ScoreHistoryPoint[]): string {
  const first = points[0];
  const last = points[points.length - 1];
  if (!first || !last) return "";
  const high = Math.max(...points.map((p) => p.score));
  const move = last.score > first.score ? "subió" : last.score < first.score ? "bajó" : "se mantuvo";
  return `Tu puntaje ${move} de ${formatPoints(first.score)} en ${formatLongPeriod(first.period)} a ${formatPoints(last.score)} en ${formatLongPeriod(last.period)}. El más alto fue ${formatPoints(high)}.`;
}

const HEIGHT = 120;
const AXIS = 24;
const INSET = 8;

/**
 * "Cómo ha cambiado" (ScoreTrendChart): one blue line over a soft fade, a point and its score on the
 * latest month, about four month labels, no y labels and no tier lines. Drawn at its real width.
 */
export function ScoreTrendChart({ history }: { history: ScoreHistoryPoint[] | undefined }) {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const measure = () => setWidth(el.clientWidth);
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  const points = chartPoints(history);
  if (points.length < 2) return null;
  const [low, high] = chartDomain(points.map((p) => p.score));
  const plot = HEIGHT - AXIS;
  // Room for the score label above the top point and the point at the edges.
  const top = 28;
  const x = (i: number) => INSET + (i * (width - 2 * INSET)) / (points.length - 1);
  const y = (score: number) => top + ((high - score) * (plot - top - INSET)) / (high - low || 1);
  const line = points.map((p, i) => `${i === 0 ? "M" : "L"}${x(i).toFixed(1)},${y(p.score).toFixed(1)}`).join(" ");
  const area = `${line} L${x(points.length - 1).toFixed(1)},${plot} L${x(0).toFixed(1)},${plot} Z`;
  const last = points[points.length - 1];
  const lastX = x(points.length - 1);
  const summary = chartSummary(points);

  return (
    <figure className="score-chart">
      <figcaption className="section-label" aria-hidden="true">
        Cómo ha cambiado
      </figcaption>
      <div ref={box} className="score-chart-plot">
        {width > 0 ? (
          <svg width={width} height={HEIGHT} viewBox={`0 0 ${width} ${HEIGHT}`} role="img" aria-label={`Cómo ha cambiado tu puntaje. ${summary}`}>
            <defs>
              <linearGradient id="score-fade" x1="0" y1="0" x2="0" y2="1">
                <stop offset="0" className="score-fade-top" />
                <stop offset="1" className="score-fade-bottom" />
              </linearGradient>
            </defs>
            <path d={area} fill="url(#score-fade)" />
            <path d={line} className="score-line" />
            <circle cx={lastX} cy={y(last.score)} r={3.5} className="score-point" />
            <text x={Math.min(Math.max(lastX, 20), width - 20)} y={y(last.score) - 10} textAnchor="middle" className="score-point-label">
              {formatPoints(last.score)}
            </text>
            {axisIndexes(points.length).map((i) => (
              <text key={points[i].period} x={x(i)} y={HEIGHT - 4} textAnchor={i === 0 ? "start" : i === points.length - 1 ? "end" : "middle"} className="score-axis">
                {monthName(points[i].period).slice(0, 3)}
              </text>
            ))}
          </svg>
        ) : null}
      </div>
    </figure>
  );
}
