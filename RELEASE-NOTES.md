Vault on the Mac and iPhone now recognizes about a hundred key and token formats, adapted from the open source gitleaks rules.
New formats include GitLab, Slack, Anthropic, OpenAI, SendGrid, Twilio, npm, PyPI, Vercel, Hugging Face, Shopify, 1Password secret keys, and age keys.
GitHub, AWS, and JWT detection is stricter, so look-alike text is no longer masked.
Images pasted into a note are no longer mistaken for keys or card numbers.
A key that is also labeled, such as api_key = followed by the key, is listed once instead of twice.
