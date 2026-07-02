# How to Upload This Project to GitHub

## Step 1 — Create a GitHub account
Go to https://github.com and sign up if you don't have an account.

## Step 2 — Create a new repository
1. Click the green "New" button on your GitHub homepage
2. Name: `olist-sales-forecasting`
3. Description: `End-to-end sales analytics and revenue forecasting on 100K real Brazilian e-commerce orders. Python + SQL Server.`
4. Set to Public
5. Do NOT tick "Add a README" — we already have one
6. Click "Create repository"

## Step 3 — Install Git
Download from https://git-scm.com/download/win and install with default settings.

## Step 4 — Open Command Prompt
Press Windows key → type cmd → press Enter.

## Step 5 — Navigate to the project folder
```
cd C:\Users\YourName\Downloads\olist_sales_project
```
Replace the path with wherever you unzipped the project.

## Step 6 — Push to GitHub
Run these commands one by one:
```
git init
git add .
git commit -m "Initial commit — Olist sales analytics and forecasting"
git branch -M main
git remote add origin https://github.com/YOURUSERNAME/olist-sales-forecasting.git
git push -u origin main
```
Replace YOURUSERNAME with your actual GitHub username.

## Step 7 — Add the chart image to your README
1. Go to your repo on GitHub
2. Click outputs/forecast_results.png
3. The image will render automatically in the README

## Step 8 — Pin the repo on your profile
1. Go to your GitHub profile page
2. Click "Customize your pins"
3. Tick olist-sales-forecasting
4. This makes it the first thing interviewers see

## What to put on your resume
Projects section:
  Olist Sales Analytics & Revenue Forecasting | Python, SQL Server, scikit-learn
  Analysed 99K real e-commerce orders across 8 joined datasets.
  Built Ridge regression forecasting model (MAPE 4.6%) on 20 months of revenue data.
  Key finding: late deliveries cut review scores from 4.30 to 2.57,
  and 96.9% of customers never return — classic acquisition vs retention problem.
  GitHub: https://github.com/YOURUSERNAME/olist-sales-forecasting
