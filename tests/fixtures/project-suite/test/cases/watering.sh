suite "watering schedule"
check "tomatoes" "$(sh src/watering.sh tomatoes)" "daily"
