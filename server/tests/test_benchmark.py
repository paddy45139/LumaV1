from pathlib import Path

from benchmark.runner import main, project_cost


def test_dry_run_makes_no_calls_and_projects_cost(tmp_path, monkeypatch):
    monkeypatch.setenv("AI_BENCHMARK_ENABLED", "false")
    corpus = Path(__file__).resolve().parent.parent / "benchmark" / "sample_corpus.json"
    assert main(["--corpus", str(corpus), "--out", str(tmp_path)]) == 0
    assert (tmp_path / "gpt-6-luna.json").exists()
    projection = project_cost(["gpt-6-luna", "gpt-6.2-sol"], [{"text": "x"}])
    assert projection["gpt-6-luna"] > 0 and projection["gpt-6.2-sol"] is None
