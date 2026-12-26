INSERT INTO app.scenarios(id,title) VALUES ('greetings','Chào hỏi và làm quen') ON CONFLICT DO NOTHING;
INSERT INTO app.scenario_revisions(scenario_id,revision,status,content)
VALUES ('greetings',1,'draft','{"learner_role":"Người học","ai_role":"Người bạn mới","goal":"Chào và giới thiệu tên","opening":{"hanzi":"你好！你叫什么名字？","pinyin":"Nǐ hǎo! Nǐ jiào shénme míngzi?","vietnamese":"Xin chào! Bạn tên gì?"},"system_prompt":"Conduct a beginner greeting role-play in Mandarin.","source":"Synthetic test fixture","license":"Internal test content","vocabulary_entry_ids":[],"hsk_level":1}'::jsonb)
ON CONFLICT (scenario_id,revision) DO NOTHING;
