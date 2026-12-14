import os
import unittest
from unittest.mock import patch

import model_factory


class ModelFactoryTests(unittest.TestCase):
    def test_deepseek_alias_uses_openai_compatible_endpoint(self):
        with patch.dict(
            os.environ,
            {
                "DEEPSEEK_API_KEY": "test-key",
                "DEEPSEEK_BASE_URL": "https://example.test/v1/",
            },
            clear=False,
        ), patch.object(model_factory, "ChatOpenAI") as chat_openai:
            model_factory.init_praxis_chat_model(model_factory.DEFAULT_BASE_MODEL)

        self.assertEqual(
            chat_openai.call_args.kwargs["model"],
            "deepseek-v4.1-flash",
        )
        self.assertEqual(
            chat_openai.call_args.kwargs["base_url"],
            "https://example.test/v1",
        )
        self.assertEqual(
            chat_openai.call_args.kwargs["api_key"].get_secret_value(),
            "test-key",
        )

    def test_model_provider_key_recognizes_deepseek_aliases(self):
        self.assertEqual(
            model_factory.model_provider_key(model_factory.DEFAULT_BASE_MODEL),
            "deepseek",
        )

    def test_assessment_summarization_uses_openai_compatible_deepseek_provider(self):
        from teams.assessment import _available_summarization_model

        with patch(
            "teams.assessment.importlib.util.find_spec",
            return_value=object(),
        ) as find_spec:
            for model_name in (
                model_factory.DEFAULT_BASE_MODEL,
                "deepseek-v4.1-flash",
            ):
                with self.subTest(model_name=model_name):
                    self.assertEqual(
                        _available_summarization_model(model_name),
                        model_name,
                    )

        self.assertEqual(find_spec.call_count, 2)
        find_spec.assert_called_with("langchain_openai")

    def test_routing_and_reply_select_light_and_hard_defaults(self):
        import models

        with patch.object(models, "init_praxis_chat_model", side_effect=lambda name: name):
            self.assertEqual(
                models.get_model("routing"),
                model_factory.DEFAULT_BASE_MODEL,
            )
            self.assertEqual(
                models.get_model("reply"),
                model_factory.DEFAULT_HARD_MODEL,
            )


if __name__ == "__main__":
    unittest.main()
