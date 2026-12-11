.pragma library

// Month grid for the calendar popout. Pure functions: no I/O, no QML types, no locale (names are
// fixed English, so the unit's locale does not matter). Months are 0-based as in Date.

const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const WEEKDAYS = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"];

function daysIn(year, month) {
    return new Date(year, month + 1, 0).getDate();
}

// Weeks of the month, Monday first: arrays of 7 with the day number, or 0 outside the month.
function weeks(year, month) {
    const offset = (new Date(year, month, 1).getDay() + 6) % 7;
    const count = daysIn(year, month);
    const rows = [];
    for (let start = 1 - offset; start <= count; start += 7) {
        const row = [];
        for (let i = 0; i < 7; i++) {
            const day = start + i;
            row.push(day >= 1 && day <= count ? day : 0);
        }
        rows.push(row);
    }
    return rows;
}

// The month `delta` months from (year, month).
function shift(year, month, delta) {
    const total = year * 12 + month + delta;
    return { year: Math.floor(total / 12), month: ((total % 12) + 12) % 12 };
}

function title(year, month) {
    return MONTHS[month] + " " + year;
}
