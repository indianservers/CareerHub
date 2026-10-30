"""Numbering-plan format checks; never claims phone ownership or delivery."""
import re
import phonenumbers

REGIONS={'India':'IN','Nepal':'NP','Bhutan':'BT','Bangladesh':'BD','Sri Lanka':'LK',
    'United Arab Emirates':'AE','United States':'US','United Kingdom':'GB','Canada':'CA',
    'Australia':'AU','Singapore':'SG','Germany':'DE','France':'FR'}

def phone(value,country='India'):
    if not value:return value
    if not isinstance(value,str) or not re.fullmatch(r'\+?[0-9\s().-]+',value):raise ValueError('Enter a phone number with a country code and supported separators')
    try:number=phonenumbers.parse(value,None if value.startswith('+')else REGIONS.get(country))
    except phonenumbers.NumberParseException:raise ValueError('Enter a phone number with a valid country code')
    if not phonenumbers.is_possible_number(number) or not phonenumbers.is_valid_number(number):raise ValueError('Phone number does not match its country numbering plan')
    return value
