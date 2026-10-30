"""Shared, institution-configurable student dropdown vocabularies."""
from copy import deepcopy

LANGUAGES=['Telugu','Hindi','English','Tamil','Kannada','Malayalam','Marathi','Urdu','Bengali','Gujarati','Punjabi','Odia','Assamese','Sanskrit','Other']
DEFAULTS={
    'nationality':['Indian','Nepalese','Bhutanese','Bangladeshi','Sri Lankan','American','British','Canadian','Australian','Other'],
    'blood_group':['A+','A-','B+','B-','AB+','AB-','O+','O-'],
    'mother_tongue':LANGUAGES,
    'language':LANGUAGES,
    'country':['India','Nepal','Bhutan','Bangladesh','Sri Lanka','United Arab Emirates','United States','United Kingdom','Canada','Australia','Singapore','Germany','France','Other'],
    'board_or_university':['CBSE','ICSE / ISC','NIOS','AP SSC','Telangana SSC','BIE Andhra Pradesh','BIE Telangana','State Board','State Board of Technical Education','Other'],
    'medium':['English','Telugu','Hindi','Tamil','Kannada','Malayalam','Marathi','Urdu','Other'],
    'occupation':['Salaried employee','Business','Self-employed','Farmer','Teacher','Government employee','Homemaker','Retired','Not employed','Other'],
    'admission_category':['General','EWS','OBC','BC-A','BC-B','BC-C','BC-D','BC-E','SC','ST','Other'],
    'programme':['B.Tech','B.E.','B.Sc','B.Com','B.A.','BCA','BBA','M.Tech','M.E.','M.Sc','MCA','MBA','Diploma','Other'],
    'degree_name':['Bachelor of Technology','Bachelor of Engineering','Bachelor of Science','Bachelor of Commerce','Bachelor of Arts','Bachelor of Computer Applications','Master of Technology','Master of Science','Master of Computer Applications','Master of Business Administration','Diploma','Other'],
    'stream':['MPC','BiPC','MEC','CEC','HEC','Science','Commerce','Arts','Vocational','Other'],
}
INDIA_STATES=['Andhra Pradesh','Arunachal Pradesh','Assam','Bihar','Chhattisgarh','Goa','Gujarat','Haryana','Himachal Pradesh','Jharkhand','Karnataka','Kerala','Madhya Pradesh','Maharashtra','Manipur','Meghalaya','Mizoram','Nagaland','Odisha','Punjab','Rajasthan','Sikkim','Tamil Nadu','Telangana','Tripura','Uttar Pradesh','Uttarakhand','West Bengal','Andaman and Nicobar Islands','Chandigarh','Dadra and Nagar Haveli and Daman and Diu','Delhi','Jammu and Kashmir','Ladakh','Lakshadweep','Puducherry']
DEFAULT_STATES={'India':INDIA_STATES}
LABELS={'nationality':'Nationalities','blood_group':'Blood groups','mother_tongue':'Mother tongues','language':'Spoken languages','country':'Countries','state':'States / provinces by country','board_or_university':'School boards / awarding bodies','medium':'Education media','occupation':'Parent / guardian occupations','admission_category':'Admission categories','programme':'Programmes','degree_name':'Degree names','stream':'School / college streams'}

def entry_catalog(config):
    config=config or {}
    lists=deepcopy(DEFAULTS)
    lists.update({key:list(values) for key,values in config.get('student_entry_lists',{}).items() if key in DEFAULTS})
    lists['branch']=list(config.get('student_branches',[]))
    states=deepcopy(DEFAULT_STATES)
    states.update(config.get('student_country_states',{}))
    return {'lists':lists,'states_by_country':states,'labels':LABELS,'record_version':config.get('entry_lists_version',0)}
