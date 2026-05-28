import os

# Токен вашего бота от @BotFather
BOT_TOKEN = os.getenv("8992676544:AAEUIkxfAXRnsgt6BlI-q8Z4-Kw2KkHdhXI")

# Токен от @CryptoBot (выдается в Crypto Pay -> Create App)
CRYPTO_BOT_TOKEN = os.getenv("588309:AA9CvSfc4N2ixsE1tAFkxJHOMEaOyPtoJY0")

# ID администратора (ваш Telegram ID), чтобы бот знал, кому отправлять уведомления о покупках
ADMIN_ID = int(os.getenv("ADMIN_ID", 0))

import asyncio
import logging
from aiogram import Bot, Dispatcher, F
from aiogram.types import Message, PreCheckoutQuery, LabeledPrice, InlineKeyboardMarkup, InlineKeyboardButton, CallbackQuery
from aiogram.filters import Command
from aiohttp import ClientSession

import config

# Логирование
logging.basicConfig(level=logging.INFO)

bot = Bot(token=config.BOT_TOKEN)
dp = Dispatcher()

# База данных тарифов (для примера)
TARIFS = {
    "basic": {"name": "Basic Plan", "stars_price": 50, "crypto_price": 5.0, "desc": "Access to basic features for 1 month."},
    "premium": {"name": "Premium Plan", "stars_price": 150, "crypto_price": 15.0, "desc": "Access to ALL features for 1 month."}
}

# Функция для создания инвойса в Crypto Bot через API
async def create_crypto_invoice(amount: float, asset: str, description: str):
    url = "https://pay.cryptomus.com/api" if "test" in config.CRYPTO_BOT_TOKEN else "https://pay.cryptobot.net/api/createInvoice"
    # Для официального @CryptoBot (Crypto Pay API):
    headers = {"Crypto-Pay-API-Token": config.CRYPTO_BOT_TOKEN}
    payload = {
        "asset": asset,
        "amount": str(amount),
        "description": description
    }
    async with ClientSession() as session:
        async with session.post("https://pay.cryptobot.net/api/createInvoice", json=payload, headers=headers) as resp:
            if resp.status == 200:
                data = await resp.json()
                if data.get("ok"):
                    return data["result"]["pay_url"]
            return None

@dp.message(Command("start"))
async def cmd_start(message: Message):
    welcome_text = (
        "👋 **Welcome to our Service!**\n\n"
        "Here you can purchase a subscription tariff plan. "
        "Please choose a tariff below:"
    )
    
    # Кнопки выбора тарифа
    kb = InlineKeyboardMarkup(inline_keyboard=[
        [InlineKeyboardButton(text="💎 Basic Plan ($5 / 50 Stars)", callback_type="", callback_data="tarif_basic")],
        [InlineKeyboardButton(text="🔥 Premium Plan ($15 / 150 Stars)", callback_type="", callback_data="tarif_premium")]
    ])
    await message.answer(welcome_text, reply_markup=kb, parse_mode="Markdown")

@dp.callback_query(F.data.startswith("tarif_"))
async def select_payment_method(callback: CallbackQuery):
    tarif_key = callback.data.split("_")[1]
    tarif = TARIFS[tarif_key]
    
    text = f"📋 **{tarif['name']}**\n_{tarif['desc']}_\n\nSelect your preferred payment method:"
    
    kb = InlineKeyboardMarkup(inline_keyboard=[
        [InlineKeyboardButton(text="🌟 Pay with Telegram Stars", callback_data=f"pay_stars_{tarif_key}")],
        [InlineKeyboardButton(text="⚡ Pay with Crypto Bot (USDT)", callback_data=f"pay_crypto_{tarif_key}")],
        [InlineKeyboardButton(text="⬅️ Back", callback_data="back_to_list")]
    ])
    await callback.message.edit_text(text, reply_markup=kb, parse_mode="Markdown")

# --- ОПЛАТА ЧЕРЕЗ TELEGRAM STARS ---
@dp.callback_query(F.data.startswith("pay_stars_"))
async def process_stars_payment(callback: CallbackQuery):
    tarif_key = callback.data.split("_")[2]
    tarif = TARIFS[tarif_key]
    
    # Инвойс для Telegram Stars (XTR)
    prices = [LabeledPrice(label=tarif["name"], amount=tarif["stars_price"])]
    
    await callback.message.delete()
    await callback.bot.send_invoice(
        chat_id=callback.message.chat.id,
        title=tarif["name"],
        description=tarif["desc"],
        payload=f"stars_{tarif_key}",
        provider_token="", # Для Stars оставляем пустым!
        currency="XTR",
        prices=prices
    )

@dp.shipping_query()
@dp.pre_checkout_query()
async def pre_checkout_handler(pre_checkout_query: PreCheckoutQuery):
    await pre_checkout_query.answer(ok=True)

@dp.message(F.successful_payment)
async def success_payment_handler(message: Message):
    payload = message.successful_payment.invoice_payload
    tarif_key = payload.split("_")[1]
    
    await message.answer(f"🎉 **Thank you!** You have successfully purchased the **{TARIFS[tarif_key]['name']}** via Telegram Stars!")
    if config.ADMIN_ID:
        await bot.send_message(config.ADMIN_ID, f"🔔 New purchase! User @{message.from_user.username} bought {tarif_key} via Stars.")

# --- ОПЛАТА ЧЕРЕЗ CRYPTO BOT ---
@dp.callback_query(F.data.startswith("pay_crypto_"))
async def process_crypto_payment(callback: CallbackQuery):
    tarif_key = callback.data.split("_")[2]
    tarif = TARIFS[tarif_key]
    
    await callback.answer("Generating payment link...")
    
    # Создаем инвойс в Crypto Bot (принимаем USDT)
    pay_url = await create_crypto_invoice(
        amount=tarif["crypto_price"], 
        asset="USDT", 
        description=f"Payment for {tarif['name']}"
    )
    
    if pay_url:
        kb = InlineKeyboardMarkup(inline_keyboard=[
            [InlineKeyboardButton(text="💸 Pay via Crypto Bot", url=pay_url)],
            [InlineKeyboardButton(text="🔄 Check Payment (Demo)", callback_data=f"check_{tarif_key}")],
            [InlineKeyboardButton(text="⬅️ Back", callback_data="back_to_list")]
        ])
        await callback.message.edit_text(
            f"🚀 **Invoice Created!**\n\nClick the button below to pay **{tarif['crypto_price']} USDT** via Crypto Bot.",
            reply_markup=kb,
            parse_mode="Markdown"
        )
    else:
        await callback.message.answer("❌ Error creating crypto invoice. Please contact support or try Stars.")

@dp.callback_query(F.data == "back_to_list")
async def back_to_start(callback: CallbackQuery):
    await callback.message.delete()
    await cmd_start(callback.message)

async def main():
    await dp.start_polling(bot)

if __name__ == "__main__":
    asyncio.run(main())
    
