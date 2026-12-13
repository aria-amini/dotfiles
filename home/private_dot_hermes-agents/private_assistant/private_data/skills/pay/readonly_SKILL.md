---
name: pay
description:
  'Pay for anything online (groceries, copays, deposits, one-off purchases)
  with a one-time card from Stripe Link that Aria approves on his phone. The
  only way to pay; never use a card saved on a site.'
---

# Pay

Every payment uses a one-time card from `link-cli`. Aria approves each one in
the Link app; the card works once, for that amount only.

- **Never pay with a card, balance, or gift card saved on the site.** If
  checkout offers one or picks one by default, switch to entering a new card.
  If the site won't allow that, stop and tell Aria.
- Never ask Aria for a card number, and never save a card on a site.
- Never open app.link.com yourself; the approve link is for Aria.
- Never pass `--approve`, `--use-approval-policy`, `--scope`, or
  `--authorization-detail`, and never run `auth upgrade`.
- If `link-cli auth status` shows `authenticated: false`, run
  `link-cli auth login --client-name "Hermes assistant" --no-financial-insights`
  and send Aria the URL and phrase it prints. Don't retry other ways.

## Steps

1. Get the final total on the checkout page, with tax, fees, and tip.
2. Create the request (amounts in cents; `--context` needs 100+ characters):

   ```sh
   link-cli spend-request create --format json \
     --amount <cents> \
     --merchant-name "<site name>" --merchant-url "<https://site>" \
     --context "<what is being bought, from whom, and why Aria asked for it>" \
     --total "type:total,display_text:Total,amount:<cents>"
   ```

3. Send Aria the `approval_url` with one line: `<merchant>: <total> for
   <what>. Approve in Link.` Aria has 30 minutes.
4. Wait: `link-cli spend-request retrieve <id> --interval 5 --max-attempts 360`.
   If it's denied or expired, stop and say so. If the total changed, make a
   new request; never pay more than the approved amount.
5. Write the card to a private file, use it, then delete it:

   ```sh
   link-cli spend-request retrieve <id> --include card --format json \
     --output-file /opt/data/link-cli/card-<id>.json
   ```

   Fill number, expiry, CVC, and billing address into the checkout form,
   place the order, then `rm /opt/data/link-cli/card-<id>.json`. Never print
   the card or put it in chat, memory, or logs.
6. Confirm the site's order or receipt page and tell Aria the result.
