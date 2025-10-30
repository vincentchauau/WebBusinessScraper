# Import libraries
from concurrent.futures import ProcessPoolExecutor
import json
from multiprocessing import Pool
import os, time, random, asyncio
import aiofiles
from dotenv import load_dotenv
from langchain_google_genai import ChatGoogleGenerativeAI
from langchain_openai import AzureChatOpenAI
from browser_use import BrowserConfig, Browser, Agent, BrowserContextConfig
from playwright.async_api import BrowserContext
from pydantic import SecretStr
from Helper import Helper

# Load environment variables from operating system
# # export AZURE_OPENAI_ENDPOINT="https://ai-propelventureslibrechatai5150296447092657.openai.azure.com"
# # export AZURE_OPENAI_API_KEY=“e1c412f79fc84bb2a5e0b89d9f632447"
# # export OPENAI_API_VERSION="2024-12-01-preview"
# AZURE_OPENAI_ENDPOINT = os.getenv("AZURE_OPENAI_ENDPOINT")
# AZURE_OPENAI_API_KEY = os.getenv("AZURE_OPENAI_API_KEY")
# OPENAI_API_VERSION = os.getenv("OPENAI_API_VERSION")

# Load environment variables from .env file
load_dotenv()
PROXY_USERNAME = os.environ.get("PROXY_USERNAME")
PROXY_PASSWORD = os.environ.get("PROXY_PASSWORD")
LLM_MODEL = os.environ.get("LLM_MODEL")
OPENAI_API_VERSION = os.environ.get("OPENAI_API_VERSION")
AZURE_OPENAI_ENDPOINT = os.environ.get("AZURE_OPENAI_ENDPOINT")
AZURE_OPENAI_API_KEY = os.environ.get("AZURE_OPENAI_API_KEY")
GOOGLE_API_KEY = os.environ.get("GOOGLE_API_KEY")
proxies = Helper.get_lines_from_file("proxies.txt")
user_agents = Helper.get_lines_from_file("user_agents.txt")
companies= Helper.get_lines_from_file("companies.txt")
gemini_models = Helper.get_lines_from_file("gemini_models.txt")
gpt_models = Helper.get_lines_from_file("gpt_models.txt")

async def get_company_infos_by_browser_ai(company_name, model = LLM_MODEL, is_user_agent = False, is_proxy = False):
    # Browser configuration
    config = BrowserConfig(
        headless=False, 
    )
    proxy = {"server": random.choice(proxies), 
            "username": PROXY_USERNAME, 
            "password": PROXY_PASSWORD}
    config.proxy = proxy if is_proxy else None
    user_agent = random.choice(user_agents)
    config.new_context_config = BrowserContextConfig(
        user_agent=user_agent if is_user_agent else None,
    )
    browser = Browser(config=config)
        
    # Model configuration
    llm = None
    if model in gpt_models:
        llm = AzureChatOpenAI(
            model=model,
            api_version=OPENAI_API_VERSION,
            azure_endpoint=AZURE_OPENAI_ENDPOINT,
            api_key=SecretStr(AZURE_OPENAI_API_KEY),
        )
    elif model in gemini_models:
        llm = ChatGoogleGenerativeAI(
            model=model,
            temperature=0,
            google_api_key=GOOGLE_API_KEY
        )

    if company_name and llm:
        # Define your task template with a placeholder for the company name
        isAutralia = True if "australia" in company_name.lower().split() else False
        company_name = company_name if isAutralia else f"{company_name} Australia"
        task = f'''Please do these things in order:
    1. Open tab "https://abr.business.gov.au/Search/ResultsActive?SearchText={company_name}" to extract:
        "business_name"
        "business_number"
        "business_registration_date"
    2. Open tab "https://www.google.com/maps/search/{company_name}" to extract:
        "business_address"
        "business_phone"
        "business_website"
    3. Open tab "https://www.google.com/search?q=site:linkedin.com+{company_name}" to extract the linkedin url then open tab with it then extract:
        "business_industry"
        "business_description"
        "number_employees"
    4. Open tab "https://www.google.com/search?q=site:linkedin.com+{company_name} cofounder or director" to extract:
        "director_or_cofounder_names"

    Return the final result as a JSON object with the following fields:
    {{
        "business_name": "",
        "business_number": "",
        "business_registration_date": "",
        "business_address": "",
        "business_phone": "",
        "business_website": "",
        "business_industry": "",
        "business_description": "",
        "number_employees": "",
        "director_or_cofounder_names": []
    }}
    If any field is not available or None or hidden behind a login wall, leave it as an empty string or empty array. Only return the JSON object — no extra text or explanations.
'''
        
        # Initialize the agent
        agent = Agent(
            browser=browser,
            task=task,
            llm=llm,
        )
        
        # Run the agent
        result = await agent.run()
        print(json.dumps(result.final_result(), indent=2))
        return result.final_result()
    return None


def run_task(company, model, is_user_agent, is_proxy):
    import asyncio
    loop = asyncio.new_event_loop()
    asyncio.set_event_loop(loop)
    return loop.run_until_complete(
        get_company_infos_by_browser_ai(company, model, is_user_agent, is_proxy)
    )

async def get_companies_infos_by_browser_ai_multiprocess(companies, model=LLM_MODEL, is_user_agent=False, is_proxy=False, max_concurrent=2):
    args = [(company, model, is_user_agent, is_proxy) for company in companies]
    
    with Pool(processes=max_concurrent) as pool:
        results = pool.starmap(run_task, args)

    async with aiofiles.open("company_infos.jsonl", "a", encoding="utf-8") as f:
        for result in results:
            await f.write(json.dumps(result, ensure_ascii=False) + "\n")
    return results

if __name__ == "__main__":
    asyncio.run(get_companies_infos_by_browser_ai_multiprocess(companies, max_concurrent=3))