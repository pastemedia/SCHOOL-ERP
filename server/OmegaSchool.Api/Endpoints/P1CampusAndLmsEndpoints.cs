using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Hostel;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Inventory;
using OmegaSchool.Domain.Library;
using OmegaSchool.Domain.Lms;
using OmegaSchool.Domain.Transport;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public sealed record CreateLibraryTitleRequest(string Isbn, string Title, string Author, string Category = "General", string? Publisher = null);
public sealed record CreateLibraryCopyRequest(Guid TitleId, string Barcode, string? ShelfLocation = null);
public sealed record IssueLoanRequest(Guid CopyId, Guid? StudentId, Guid? EmployeeId, DateOnly DueDate);
public sealed record ReturnLoanRequest(decimal FinePerDay = 5m, string Condition = "Good");

public sealed record CreateRouteRequest(string Code, string Name, decimal MonthlyFee);
public sealed record CreateVehicleRequest(string RegistrationNumber, int SeatCapacity, string? DriverName = null, string? DriverPhone = null, Guid? RouteId = null);
public sealed record CreateTransportAssignmentRequest(Guid StudentId, Guid VehicleId, Guid RouteId, Guid? StopId = null);

public sealed record CreateInventoryItemRequest(string Sku, string Name, string Unit, decimal UnitCost, decimal ReorderLevel = 5);
public sealed record CreateStockMovementRequest(Guid ItemId, StockMovementType MovementType, decimal Quantity, string? Reason = null);
public sealed record CreatePurchaseRequestDto(Guid ItemId, decimal RequestedQuantity, string Reason);

public sealed record CreateBuildingRequest(string Name, string GenderCategory = "Mixed");
public sealed record CreateHostelRoomRequest(Guid BuildingId, string RoomNumber, int BedCapacity, decimal MonthlyFee);
public sealed record CreateHostelAllocationRequest(Guid RoomId, Guid StudentId, int BedNumber);

public sealed record CreateAssignmentRequest(Guid SectionId, Guid SubjectId, string Title, string Description, DateOnly DueDate, decimal MaxScore = 100m);
public sealed record SubmitAssignmentRequest(Guid StudentId, string ResponseText);
public sealed record GradeSubmissionRequest(decimal Score, string? Feedback = null);

public static class P1CampusAndLmsEndpoints
{
    public static void MapP1CampusAndLmsEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();

        // LIB: Library titles, barcode copies, issue/return with overdue fine
        api.MapGet("/library/titles", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.LibraryTitles.AsNoTracking().Include(t => t.Copies)
                .Where(t => t.SchoolId == current.SchoolId).OrderBy(t => t.Title).ToListAsync()));

        api.MapPost("/library/titles", async (CreateLibraryTitleRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian)) throw DomainException.Forbidden();
            var title = new LibraryTitle
            {
                SchoolId = current.SchoolId,
                Isbn = req.Isbn.Trim(),
                Title = req.Title.Trim(),
                Author = req.Author.Trim(),
                Category = req.Category.Trim(),
                Publisher = req.Publisher?.Trim(),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.LibraryTitles.Add(title);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/library/titles/{title.Id}", title);
        });

        api.MapPost("/library/copies", async (CreateLibraryCopyRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian)) throw DomainException.Forbidden();
            var copy = new LibraryCopy
            {
                SchoolId = current.SchoolId,
                TitleId = req.TitleId,
                Barcode = req.Barcode.Trim().ToUpperInvariant(),
                ShelfLocation = req.ShelfLocation?.Trim(),
                Status = CopyStatus.Available,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.LibraryCopies.Add(copy);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/library/copies/{copy.Id}", copy);
        });

        api.MapGet("/library/loans", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.LibraryLoans.AsNoTracking().Where(l => l.SchoolId == current.SchoolId).OrderByDescending(l => l.IssuedAtUtc).ToListAsync());
        });

        api.MapPost("/library/loans/issue", async (IssueLoanRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian)) throw DomainException.Forbidden();
            var copy = await db.LibraryCopies.FirstOrDefaultAsync(c => c.Id == req.CopyId && c.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("LibraryCopy", req.CopyId);
            var loan = LibraryLoan.Issue(current.SchoolId, copy, current.UserId, req.StudentId, req.EmployeeId, req.DueDate);
            db.LibraryLoans.Add(loan);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/library/loans/{loan.Id}", loan);
        });

        api.MapPost("/library/loans/{id:guid}/return", async (Guid id, ReturnLoanRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian)) throw DomainException.Forbidden();
            var loan = await db.LibraryLoans.FirstOrDefaultAsync(l => l.Id == id && l.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("LibraryLoan", id);
            var copy = await db.LibraryCopies.FirstAsync(c => c.Id == loan.CopyId);
            var fine = loan.Return(copy, DateTimeOffset.UtcNow, req.FinePerDay, req.Condition);
            await db.SaveChangesAsync();
            return Results.Ok(new { loan.Id, fineAmount = fine, copyStatus = copy.Status.ToString(), loan.ReturnedAtUtc });
        });

        // TRN: Transport routes, vehicles, seat capacity enforced assignments
        api.MapGet("/transport/routes", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.TransportRoutes.AsNoTracking().Include(r => r.Stops).Where(r => r.SchoolId == current.SchoolId).ToListAsync()));

        api.MapPost("/transport/routes", async (CreateRouteRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk)) throw DomainException.Forbidden();
            var route = new TransportRoute
            {
                SchoolId = current.SchoolId,
                Code = req.Code.Trim().ToUpperInvariant(),
                Name = req.Name.Trim(),
                MonthlyFee = Money.NonNegative(req.MonthlyFee).Amount,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TransportRoutes.Add(route);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/transport/routes/{route.Id}", route);
        });

        api.MapGet("/transport/vehicles", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.TransportVehicles.AsNoTracking().Where(v => v.SchoolId == current.SchoolId).ToListAsync()));

        api.MapPost("/transport/vehicles", async (CreateVehicleRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk)) throw DomainException.Forbidden();
            if (req.SeatCapacity <= 0) throw DomainException.Validation("SeatCapacity must be positive.");
            var v = new TransportVehicle
            {
                SchoolId = current.SchoolId,
                RegistrationNumber = req.RegistrationNumber.Trim().ToUpperInvariant(),
                SeatCapacity = req.SeatCapacity,
                DriverName = req.DriverName?.Trim(),
                DriverPhone = req.DriverPhone?.Trim(),
                RouteId = req.RouteId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TransportVehicles.Add(v);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/transport/vehicles/{v.Id}", v);
        });

        api.MapPost("/transport/assignments", async (CreateTransportAssignmentRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk)) throw DomainException.Forbidden();
            var vehicle = await db.TransportVehicles.AsNoTracking().FirstOrDefaultAsync(v => v.Id == req.VehicleId && v.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("TransportVehicle", req.VehicleId);
            var activeCount = await db.TransportAssignments.CountAsync(a => a.VehicleId == vehicle.Id && a.IsActive);
            if (activeCount >= vehicle.SeatCapacity)
                throw DomainException.Conflict($"Vehicle '{vehicle.RegistrationNumber}' is at full capacity ({vehicle.SeatCapacity} seats).");

            var assign = new TransportAssignment
            {
                SchoolId = current.SchoolId,
                StudentId = req.StudentId,
                VehicleId = req.VehicleId,
                RouteId = req.RouteId,
                StopId = req.StopId,
                IsActive = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TransportAssignments.Add(assign);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/transport/assignments/{assign.Id}", assign);
        });

        // INV: Inventory items, immutable stock ledger, purchase requests
        api.MapGet("/inventory/items", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.InventoryItems.AsNoTracking().Where(i => i.SchoolId == current.SchoolId).OrderBy(i => i.Sku).ToListAsync());
        });

        api.MapPost("/inventory/items", async (CreateInventoryItemRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();
            var item = new InventoryItem
            {
                SchoolId = current.SchoolId,
                Sku = req.Sku.Trim().ToUpperInvariant(),
                Name = req.Name.Trim(),
                Unit = req.Unit.Trim(),
                UnitCost = Money.NonNegative(req.UnitCost).Amount,
                ReorderLevel = Money.NonNegative(req.ReorderLevel).Amount,
                QuantityOnHand = 0m,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.InventoryItems.Add(item);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/inventory/items/{item.Id}", item);
        });

        api.MapPost("/inventory/movements", async (CreateStockMovementRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();
            var item = await db.InventoryItems.FirstOrDefaultAsync(i => i.Id == req.ItemId && i.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("InventoryItem", req.ItemId);
            var movement = item.ApplyMovement(req.MovementType, req.Quantity, current.UserId, req.Reason?.Trim());
            db.StockMovements.Add(movement);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/inventory/movements/{movement.Id}", new { movement.Id, itemId = item.Id, balanceAfter = movement.BalanceAfter });
        });

        api.MapPost("/inventory/purchase-requests", async (CreatePurchaseRequestDto req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            var item = await db.InventoryItems.AsNoTracking().FirstOrDefaultAsync(i => i.Id == req.ItemId && i.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("InventoryItem", req.ItemId);
            var qty = Money.Positive(req.RequestedQuantity).Amount;
            var pr = new PurchaseRequest
            {
                SchoolId = current.SchoolId,
                ItemId = item.Id,
                RequestedQuantity = qty,
                EstimatedTotalCost = decimal.Round(qty * item.UnitCost, 2, MidpointRounding.AwayFromZero),
                Reason = req.Reason.Trim(),
                Status = PurchaseRequestStatus.Pending,
                RequestedByUserId = current.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.PurchaseRequests.Add(pr);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/inventory/purchase-requests/{pr.Id}", pr);
        });

        api.MapPost("/inventory/purchase-requests/{id:guid}/approve", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var pr = await db.PurchaseRequests.FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("PurchaseRequest", id);
            authz.EnsureCanApproveFinance(pr.RequestedByUserId);
            pr.Status = PurchaseRequestStatus.Approved;
            pr.ApprovedByUserId = current.UserId;
            pr.DecidedAtUtc = DateTimeOffset.UtcNow;
            await db.SaveChangesAsync();
            return Results.Ok(pr);
        });

        // HST: Hostel buildings, rooms, bed capacity allocations
        api.MapGet("/hostel/buildings", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.HostelBuildings.AsNoTracking().Include(b => b.Rooms).Where(b => b.SchoolId == current.SchoolId).ToListAsync());
        });

        api.MapPost("/hostel/buildings", async (CreateBuildingRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var b = new HostelBuilding { SchoolId = current.SchoolId, Name = req.Name.Trim(), GenderCategory = req.GenderCategory.Trim(), CreatedBy = current.UserId, UpdatedBy = current.UserId };
            db.HostelBuildings.Add(b);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/hostel/buildings/{b.Id}", b);
        });

        api.MapPost("/hostel/rooms", async (CreateHostelRoomRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            if (req.BedCapacity <= 0) throw DomainException.Validation("BedCapacity must be positive.");
            var r = new HostelRoom
            {
                SchoolId = current.SchoolId,
                BuildingId = req.BuildingId,
                RoomNumber = req.RoomNumber.Trim(),
                BedCapacity = req.BedCapacity,
                MonthlyFee = Money.NonNegative(req.MonthlyFee).Amount,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.HostelRooms.Add(r);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/hostel/rooms/{r.Id}", r);
        });

        api.MapPost("/hostel/allocations", async (CreateHostelAllocationRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var room = await db.HostelRooms.AsNoTracking().FirstOrDefaultAsync(r => r.Id == req.RoomId && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("HostelRoom", req.RoomId);
            var activeInRoom = await db.HostelAllocations.Where(a => a.RoomId == room.Id && a.IsActive).ToListAsync();
            if (activeInRoom.Count >= room.BedCapacity)
                throw DomainException.Conflict($"Hostel room '{room.RoomNumber}' is at full bed capacity ({room.BedCapacity}).");
            if (activeInRoom.Any(a => a.BedNumber == req.BedNumber))
                throw DomainException.Conflict($"Bed #{req.BedNumber} in room '{room.RoomNumber}' is already occupied.");

            var alloc = new HostelAllocation
            {
                SchoolId = current.SchoolId,
                RoomId = room.Id,
                StudentId = req.StudentId,
                BedNumber = req.BedNumber,
                IsActive = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.HostelAllocations.Add(alloc);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/hostel/allocations/{alloc.Id}", alloc);
        });

        api.MapPost("/hostel/allocations/{id:guid}/vacate", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var alloc = await db.HostelAllocations.FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("HostelAllocation", id);
            alloc.IsActive = false;
            alloc.CheckOutDate = DateOnly.FromDateTime(DateTime.UtcNow);
            await db.SaveChangesAsync();
            return Results.Ok(alloc);
        });

        // LMS: Homework & Assignments
        api.MapGet("/lms/assignments", async (Guid? sectionId, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var q = db.Assignments.AsNoTracking().Where(a => a.SchoolId == current.SchoolId);
            if (current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                var childSectionIds = await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.SectionId)
                    .Distinct()
                    .ToListAsync();
                q = q.Where(a => childSectionIds.Contains(a.SectionId));
            }
            if (sectionId is not null) q = q.Where(a => a.SectionId == sectionId);
            return Results.Ok(await q.OrderByDescending(a => a.DueDate).ToListAsync());
        });

        api.MapPost("/lms/assignments", async (CreateAssignmentRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanEnterMarksAsync(req.SectionId, req.SubjectId);
            var a = new Assignment
            {
                SchoolId = current.SchoolId,
                SectionId = req.SectionId,
                SubjectId = req.SubjectId,
                CreatedByTeacherId = current.UserId,
                Title = req.Title.Trim(),
                Description = req.Description.Trim(),
                DueDate = req.DueDate,
                MaxScore = Money.Positive(req.MaxScore, "MaxScore").Amount,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Assignments.Add(a);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/lms/assignments/{a.Id}", a);
        });

        api.MapGet("/lms/assignments/{id:guid}/submissions", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var assignment = await db.Assignments.AsNoTracking().FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Assignment", id);

            var subsQ = db.AssignmentSubmissions.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId && s.AssignmentId == assignment.Id);

            if (current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                await authz.EnsureCanAccessSectionAsync(assignment.SectionId, requireWrite: false);
            }
            else
            {
                var authorizedStudentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                subsQ = subsQ.Where(s => authorizedStudentIds.Contains(s.StudentId));
            }

            var subs = await subsQ
                .Join(
                    db.Students.AsNoTracking().Where(st => st.SchoolId == current.SchoolId),
                    sub => sub.StudentId,
                    st => st.Id,
                    (sub, st) => new
                    {
                        sub.Id,
                        sub.AssignmentId,
                        sub.StudentId,
                        studentName = st.FullName,
                        admissionNumber = st.AdmissionNumber,
                        sub.ResponseText,
                        sub.Status,
                        sub.Score,
                        sub.Feedback,
                        submittedAtUtc = sub.CreatedAtUtc,
                        sub.GradedAtUtc
                    })
                .OrderByDescending(x => x.submittedAtUtc)
                .ToListAsync();

            return Results.Ok(subs);
        });

        api.MapPost("/lms/assignments/{id:guid}/submissions", async (Guid id, SubmitAssignmentRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            await authz.EnsureCanAccessStudentAsync(req.StudentId, requireFinance: false);
            var assignment = await db.Assignments.AsNoTracking().FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Assignment", id);
            var sub = new AssignmentSubmission
            {
                SchoolId = current.SchoolId,
                AssignmentId = assignment.Id,
                StudentId = req.StudentId,
                ResponseText = req.ResponseText.Trim(),
                Status = "Submitted",
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.AssignmentSubmissions.Add(sub);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/lms/submissions/{sub.Id}", sub);
        });

        api.MapPost("/lms/submissions/{id:guid}/grade", async (Guid id, GradeSubmissionRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            var sub = await db.AssignmentSubmissions.FirstOrDefaultAsync(s => s.Id == id && s.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("AssignmentSubmission", id);
            var assignment = await db.Assignments.AsNoTracking().FirstAsync(a => a.Id == sub.AssignmentId);
            await authz.EnsureCanEnterMarksAsync(assignment.SectionId, assignment.SubjectId);
            sub.Grade(req.Score, assignment.MaxScore, req.Feedback, current.UserId);
            await db.SaveChangesAsync();
            return Results.Ok(sub);
        });
    }
}
