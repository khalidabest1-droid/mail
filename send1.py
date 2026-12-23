import socket
import dns.resolver
import time
import uuid
import random
import base64
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from email.utils import formatdate, make_msgid

# List of reputable domains for randomization
REPUTABLE_DOMAINS = [
    "yahoo.com", "aol.com", "comcast.net", "verizon.net", "att.net",
    "outlook.com", "hotmail.com", "icloud.com", "protonmail.com", "gmx.com",
    "zoho.com", "yandex.com", "mail.com", "live.com", "msn.com",
    "bt.com", "virginmedia.com", "sky.com", "orange.fr", "sbcglobal.net"
]

# List of common mailer names
MAILER_NAMES = [
    "Apple Mail", "Thunderbird", "Yahoo Mail", "AOL Mail", "Proton Mail",
    "Roundcube", "SquirrelMail", "Zimbra", "Horde", "Open-Xchange"
]

# List of possible HELO/EHLO identifiers
HELO_IDENTIFIERS = [
    "mx01", "mx02", "smtp01", "smtp02", "mailout", "mailin", "relay01", "relay02",
    "gateway01", "gateway02", "server01", "server02", "node01", "node02", "mta01",
    "mta02", "outbound01", "outbound02", "inbound01", "inbound02", "smtprelay01",
    "smtprelay02", "mailserver01", "mailserver02", "mxbackup01", "mxbackup02"
]

# Cache for MX records to avoid repeated DNS lookups
MX_CACHE = {}

# Subject rotation variables
SUBJECTS = []
current_subject_index = 0
emails_sent_in_current_subject = 0
SUBJECT_ROTATION_INTERVAL = 60 # Rotate subject every 200 emails

# === Logging Function ===
def log_error(recipient, message):
    with open('error_log.txt', 'a', encoding='utf-8') as f:
        f.write(f"{datetime.now().isoformat()} | {recipient} | {message}\n")

def generate_message_id():
    """Generate a unique Message-ID based on the provided format"""
    timestamp = datetime.now().strftime("%Y%m%d%H%M%S")
    random_id = random.randint(10000000, 99999999)
    random_num = random.randint(100000, 999999)
    return f"<{timestamp}.{random_id}.{random_num}@sailthru.com>"

def get_mx_record(domain):
    """Get MX record for domain with caching"""
    if domain in MX_CACHE:
        return MX_CACHE[domain]
    
    try:
        mx_records = dns.resolver.resolve(domain, 'MX')
        mx_record = str(mx_records[0].exchange)
        MX_CACHE[domain] = mx_record
        return mx_record
    except Exception as e:
        raise Exception(f"Failed to resolve MX for {domain}: {str(e)}")

def get_next_subject():
    """Get the next subject and rotate if needed"""
    global current_subject_index, emails_sent_in_current_subject
    
    if not SUBJECTS:
        return "Don't risk it — lock in safe cloud access today"
    
    # Get current subject
    current_subject = SUBJECTS[current_subject_index]
    
    # Update counter and check if we need to rotate
    emails_sent_in_current_subject += 1
    if emails_sent_in_current_subject >= SUBJECT_ROTATION_INTERVAL:
        emails_sent_in_current_subject = 0
        current_subject_index = (current_subject_index + 1) % len(SUBJECTS)
        print(f"Rotating to next subject: {SUBJECTS[current_subject_index]}")
    
    return current_subject

# === Email Sending Function ===
def send_email(from_name, sender_email, recipients, body, batch_number):
    if not recipients:
        return
    
    try:
        # Get the current subject for this batch
        subject = get_next_subject()
        
        # Get domain from first recipient (assuming all recipients have same domain)
        domain = recipients[0].split('@')[1]
        mx_record = get_mx_record(domain)

        server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        server.settimeout(10)
        server.connect((mx_record, 25))
        server.recv(1024)

        # Use a random HELO identifier
        helo_id = random.choice(HELO_IDENTIFIERS)
        server.sendall(f"HELO {helo_id}\r\n".encode())
        server.recv(1024)

        server.sendall(f"MAIL FROM:<{sender_email}>\r\n".encode())
        mail_from_response = server.recv(1024).decode()
        if not mail_from_response.startswith("250"):
            raise Exception(f"MAIL FROM rejected: {mail_from_response.strip()}")

        failed_recipients = []

        for recipient in recipients:
            server.sendall(f"RCPT TO:<{recipient}>\r\n".encode())
            rcpt_response = server.recv(1024).decode()
            if not rcpt_response.startswith("250"):
                log_error(recipient, f"RCPT TO failed: {rcpt_response.strip()}")
                failed_recipients.append(recipient)

        if len(failed_recipients) == len(recipients):
            print(f"All recipients failed for batch. Skipping DATA stage.")
            server.sendall(b"QUIT\r\n")
            server.recv(1024)
            server.close()
            return

        server.sendall(b"DATA\r\n")
        data_response = server.recv(1024).decode()
        if not data_response.startswith("354"):
            raise Exception(f"DATA command failed: {data_response.strip()}")

        # Generate dynamic message ID only
        message_id = generate_message_id()
        
        # First recipient in To:, rest in Bcc:
        to_recipient = recipients[0]
        bcc_recipients = recipients[1:] if len(recipients) > 1 else []

        email_data = (f"Received: from altprdrgo001.altice.prod.cloud.openwave.ai (altprdrgo001.altice.prod.cloud.openwave.ai. [66.179.105.122]) by mx.google.com with ESMTPS id af79cd13be357-8b2dc316497si75379785a.1240.2025.11.15.16.41.45 (version=TLS1_3 cipher=TLS_AES_256_GCM_SHA384 bits=256/256); Sat, 15 Nov 2025 16:41:46 -0800 (PST)\r\n"
                      f"From: \"alolo\" <stes@cruisekipizzalao.co.uk>\r\n"
                      f"Reply-To: data@starlink.me\r\n"
                      f"To: {to_recipient}\r\n"
                      f"Message-ID: {message_id}\r\n"
                      f"Subject: {subject}\r\n"
                      f"MIME-Version: 1.0\r\n"
                      f"Content-Type: text/html; charset=utf-8;\"\r\n"
                      f"Precedence: bulk\r\n"
		      f"X-RG-Env-Sender: SRS0=F4/s=5Y=microsoft.com=azure-noreply@optonline.net\r\n"
                      f"x-job: 8662-41540615-20250914\r\n"
                      f"X-Feedback-ID: 8662:41540615:campaign:sailthru\r\n"
                      f"X-TM-ID: 20250914140057.41540615.213774\r\n"
                      f"X-Info: Message sent by sailthru.com customer The Atlantic\r\n"
                      f"X-Info: We do not permit unsolicited commercial email\r\n"
                      f"X-Info: Please report abuse by forwarding complete headers to\r\n"
                      f"X-Info: domainabuse@czxcxmnmzxnm.com\r\n"
                      f"X-Mailer: xcxzczxc.com\r\n"
                      f"X-JMailer: axcxmcmx,zcmo001.altice.prod.cloud.openwave.ai\r\n"
                      f"List-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n"
                      f"X-Unsubscribe-Web:\r\n"
                      f"List-Unsubscribe:\r\n")
        
        if bcc_recipients:
            email_data += f"Bcc: {', '.join(bcc_recipients)}\r\n"
        
        email_data += ("\r\n"
                      f"{body}\r\n"
                      ".\r\n")

        server.sendall(email_data.encode())
        message_response = server.recv(1024).decode()
        if not message_response.startswith("250"):
            for recipient in recipients:
                if recipient not in failed_recipients:
                    log_error(recipient, f"DATA failed: {message_response.strip()}")
            print("Message body rejected.")

        server.sendall(b"QUIT\r\n")
        server.recv(1024)
        server.close()

        if failed_recipients:
            print(f"Batch {batch_number} sent with {len(failed_recipients)} failures.")
        else:
            print(f"Batch {batch_number} of {len(recipients)} emails sent successfully!")

    except Exception as e:
        for recipient in recipients:
            log_error(recipient, f"Exception: {str(e)}")
        print(f"Batch {batch_number} failed with error: {str(e)}")

# === Read Email Body ===
def read_email_body(file_path):
    with open(file_path, 'r', encoding='utf-8') as file:
        return file.read()

# === Read Recipient List ===
def read_email_list(file_path):
    with open(file_path, 'r', encoding='utf-8') as file:
        return [line.strip() for line in file if line.strip()]

# === Read Domain List ===
def read_domain_list(file_path):
    with open(file_path, 'r', encoding='utf-8') as file:
        return [line.strip() for line in file if line.strip()]

# === Read Subject List ===
def read_subject_list(file_path):
    try:
        with open(file_path, 'r', encoding='utf-8') as file:
            subjects = [line.strip() for line in file if line.strip()]
            print(f"Loaded {len(subjects)} subjects from {file_path}")
            return subjects
    except FileNotFoundError:
        print(f"Warning: {file_path} not found. Using default subject.")
        return ["Don't risk it | lock in safe cloud access today"]

# === Batching Helper ===
def batch_email_list(email_list, batch_size):
    for i in range(0, len(email_list), batch_size):
        yield email_list[i:i + batch_size]

# === Main ===
email_body = read_email_body('email.html')
recipients = read_email_list('data.txt')
domains = read_domain_list('domain.txt')
SUBJECTS = read_subject_list('subject.txt')

# Pre-cache MX record for the first domain found in recipients
if recipients:
    first_domain = recipients[0].split('@')[1]
    print(f"Pre-caching MX record for domain: {first_domain}")
    try:
        get_mx_record(first_domain)
        print(f"MX record cached successfully for {first_domain}")
    except Exception as e:
        print(f"Warning: Failed to cache MX record for {first_domain}: {str(e)}")

# DECODED FROM NAME (replace with your actual decoded text)
from_name = "Dghtd Ohjkd"

batch_size = 100
max_threads = 50
with ThreadPoolExecutor(max_workers=max_threads) as executor:
    for idx, batch in enumerate(batch_email_list(recipients, batch_size)):
        domain_idx = idx % len(domains)
        current_domain = domains[domain_idx]
        sender_email = f"SRS0=F4/s=5Y=microsoft.com=azure-noreply_{int(time.time())}.{random.randint(1000000000, 9999999999)}.{random.randint(10000000, 99999999)}@{current_domain}"
        executor.submit(send_email, from_name, sender_email, batch, email_body, idx + 1)